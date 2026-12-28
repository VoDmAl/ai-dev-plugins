#!/bin/bash
# intercom-common.sh — sourced resolvers for the /vdm:intercom skill.
#
# The intercom store is a SINGLE machine-level mailbox that lives OUTSIDE all
# repositories (Decision Log #1 in docs/tasks/intercom-skill/workitem.md), so
# there is no per-repo .gitignore and nothing to commit. Messages are routed by
# a project's CANONICAL IDENTITY derived from its git remote slug — never the
# directory basename, which is unstable across clones (DL #4).
#
# The registry (<store>/_registry/<identity>.json) doubles as the AGENT
# DIRECTORY: one entry per project, carrying the canonical identity, the
# machine-derived aliases (directory basename, owner/repo), the HUMAN names the
# user actually says ("vdm", "the intercom agent"), a one-line description, and
# every remote the project has been seen under. A sender resolves ANY of those
# to the canonical inbox, so a brief lands on the first try (v2.21.0).
#
# NOT a hook and NOT mirrored to vdm-git — intercom ships in the vdm plugin only.
# Sourced by scripts/intercom.sh (CLI), scripts/intercom-reminder.sh (hook) and
# scripts/intercom-identity-check.sh (SessionStart hook).
#
# Every function FAILS OPEN: absence of git or jq must never break the caller.
# Worst case a resolver returns a basename fallback or skips registry upkeep.
# Target: bash 3.2 (macOS default) — no ${var,,}, no mapfile, no declare -A.

_INTERCOM_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# vdm_config_read (per-project .claude/vdm-plugins.json) — used for the optional
# intercom.identity override. Sourced best-effort; guarded at every call site.
# shellcheck disable=SC1091
. "$_INTERCOM_LIB_DIR/../lib/config-read.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$_INTERCOM_LIB_DIR/../lib/hq-session.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$_INTERCOM_LIB_DIR/../lib/path-down.sh" 2>/dev/null || true

# The kind of a session — intercom, HQ, focused — is vdx's to say, in VDX_*. The
# plugin's eval harness (`claude plugin eval`) passes a run only variables named
# EVAL_*, so a case names the kind as EVAL_VDX_*, and it stands in for vdx's own
# only where vdx set none: a real session's kind is never overridden. Nothing
# outside that harness sets EVAL_* (intercom-skill-weight, DL #3). Shell variables,
# not exported: everything sourced here, hq-session.sh included, reads them.
[ -n "${VDX_INTERCOM+x}" ] || [ -z "${EVAL_VDX_INTERCOM:-}" ] || VDX_INTERCOM="$EVAL_VDX_INTERCOM"
[ -n "${VDX_HQ+x}" ]       || [ -z "${EVAL_VDX_HQ:-}" ]       || VDX_HQ="$EVAL_VDX_HQ"
[ -n "${VDX_FOCUSED+x}" ]  || [ -z "${EVAL_VDX_FOCUSED:-}" ]  || VDX_FOCUSED="$EVAL_VDX_FOCUSED"

# _intercom_mktemp [-d] — a temporary file (or folder) under $TMPDIR. A bare `mktemp`
# on macOS ignores $TMPDIR and asks the system for the user's temp folder, which a
# sandbox may close: under `claude plugin eval` every write of intercom — take,
# reply, register — failed there with "Operation not permitted" (2026-12-02,
# intercom-skill-weight). Some call sites already passed a template; now all do.
# For what stays outside the store; what is moved into it is written beside its place
# (_intercom_beside).
_intercom_mktemp() {
  if [ "${1:-}" = -d ]; then mktemp -d "${TMPDIR:-/tmp}/intercom.XXXXXX"; else mktemp "${TMPDIR:-/tmp}/intercom.XXXXXX"; fi
}

# _intercom_beside <file> — a temporary file in the folder of the file it will replace:
# `mv` is a rename only within one volume, and the store may lie on another than $TMPDIR,
# where it becomes a copy over a file others read (crystal vdm-store-unreachable).
# The name begins with a dot and has no `.md` or `.json` at its end: no reader of an
# inbox or of the registry takes it. One left by a run cut short travels with the store
# to every machine, holds nothing its letter or entry does not, and goes at the next
# write into the same folder an hour later.
_intercom_beside() {
  local d="${1%/*}" t
  for t in "$d"/.intercom-tmp.*; do
    [ -e "$t" ] || break
    find "$d" -maxdepth 1 -name '.intercom-tmp.*' -mmin +60 -exec rm -f {} + 2>/dev/null
    break
  done
  mktemp "$d/.intercom-tmp.XXXXXX" 2>/dev/null
}

# _intercom_replace <file> <text> — the file becomes that text, whole or not at all.
_intercom_replace() {
  local tmp
  tmp="$(_intercom_beside "$1")" && [ -n "$tmp" ] || return 1
  printf '%s\n' "$2" > "$tmp" 2>/dev/null && mv -f "$tmp" "$1" 2>/dev/null && return 0
  rm -f "$tmp" 2>/dev/null
  return 1
}

# ---------------------------------------------------------------------------
# Store root resolution (DL #3): env → global config → namespaced default.
# ---------------------------------------------------------------------------

intercom_store_root() {
  local root=""
  if [ -n "${VDM_INTERCOM_ROOT:-}" ]; then
    root="$VDM_INTERCOM_ROOT"
  else
    local gcfg="$HOME/.claude/vdm-plugins.json"
    if command -v jq >/dev/null 2>&1 && [ -f "$gcfg" ]; then
      local r
      r="$(jq -r '.intercom.root // empty' "$gcfg" 2>/dev/null)"
      [ -n "$r" ] && root="$r"
    fi
  fi
  [ -n "$root" ] || root="$HOME/.claude/vdm/intercom"
  # Expand a leading ~ (env/config values may be written with a tilde).
  case "$root" in
    "~")   root="$HOME" ;;
    "~/"*) root="$HOME/${root#\~/}" ;;
  esac
  printf '%s' "$root"
}

# intercom_sq <text> — the text as one single-quoted shell word: what a printed
# command carries must reach the script as it was, and in double quotes the shell
# reads `$145` and a backquote first (shell-dollar-in-double-quotes).
intercom_sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

intercom_registry_dir() { printf '%s/_registry' "$(intercom_store_root)"; }

# intercom_store_down [<identity>] — prints why the store cannot be read now, and fails
# when it can: its root, its registry and that agent's inbox. Every reader asks before it
# takes what it did not find for what is not there. A new machine's store, not made yet,
# is not down (lib/path-down.sh).
intercom_store_down() {
  local root d
  command -v vdm_path_down >/dev/null 2>&1 || return 1
  root="$(intercom_store_root)"
  vdm_path_down "$root" && return 0
  for d in "$root/_registry" ${1:+"$root/$1"}; do
    vdm_path_down "$d" existing && return 0
  done
  return 1
}

# ---------------------------------------------------------------------------
# Identity resolution (DL #4): config override → git remote slug → basename.
# Canonical granularity = repo-slug (last path segment, lowercased) — DL #7.
# ---------------------------------------------------------------------------

# Whose call this is — the project's name and its remote — is asked a dozen times in one
# `send`, each time of git again (crystal intercom-suite-split, #1). The CLI asks once, in
# its own shell (`_intercom_remember_place`), since callers ask from inside `$(...)`, where
# a value computed is thrown away. Kept by the directory and git's location variables: a
# subshell that moved to another checkout asks for itself. Nothing else is remembered:
# letters, their marks and the registry change under a running call and are read each time.
_intercom_place() { _IC_PLACE_NOW="$PWD|${GIT_DIR-}|${GIT_WORK_TREE-}|${GIT_COMMON_DIR-}"; }

_intercom_remember_place() {
  _intercom_place
  _IC_PLACE=""; _IC_PLACE_ID=""   # what follows is asked of git, not of an earlier answer
  # An answer is kept with its line ends: `x` holds what `$(...)` would cut.
  _IC_PLACE_URL="$(intercom_remote_url; printf x)"
  _IC_PLACE="$_IC_PLACE_NOW"      # the name below is made of the remote just read
  _IC_PLACE_ID="$(intercom_identity; printf x)"
}

_intercom_place_known() {
  [ -n "${_IC_PLACE:-}" ] || return 1
  _intercom_place
  [ "$_IC_PLACE" = "$_IC_PLACE_NOW" ]
}

intercom_remote_url() {
  if _intercom_place_known; then printf '%s' "${_IC_PLACE_URL%x}"; return 0; fi
  git remote get-url origin 2>/dev/null || true
}

# _intercom_is_plain <text> — small latin letters, digits, `.` and `-` only: lowercasing
# leaves it as it is, and no process is started to find that out. The letters are written
# out: a range follows the locale's order, and in some of them `a-z` takes capitals in.
_intercom_is_plain() {
  case "$1" in ""|*[!abcdefghijklmnopqrstuvwxyz0123456789.-]*) return 1 ;; esac
}

# Normalize a git remote URL to a lowercase repo slug (last path segment, no .git).
# Handles both scp-style (git@host:owner/repo.git) and url-style (https://…/repo.git).
_intercom_slug_from_url() {
  local url="$1" slug
  [ -n "$url" ] || return 1
  slug="${url%.git}"   # strip trailing .git
  slug="${slug%/}"     # strip a trailing slash
  slug="${slug##*/}"   # take the segment after the last slash
  slug="${slug##*:}"   # scp-style with no slash after host: git@host:name
  [ -n "$slug" ] || return 1
  if _intercom_is_plain "$slug"; then printf '%s' "$slug"; return 0; fi
  printf '%s' "$slug" | tr '[:upper:]' '[:lower:]'
}

# Extract a lowercase owner/repo pair from a remote URL, or fail (return 1) when
# the URL carries no owner segment. Used only for registry aliases.
_intercom_owner_repo_from_url() {
  local url="$1" path
  [ -n "$url" ] || return 1
  url="${url%.git}"
  case "$url" in
    *://*)  path="${url#*://}"; path="${path#*/}" ;;   # scheme://host/owner/repo
    *@*:*)  path="${url##*:}" ;;                        # scp: git@host:owner/repo
    *)      path="$url" ;;
  esac
  case "$path" in
    */*) printf '%s' "$path" | tr '[:upper:]' '[:lower:]' ;;
    *)   return 1 ;;
  esac
}

# A session run from $HOME (or /) is not a project, and its basename is not an
# identity — on this machine `basename $HOME` is literally `vdm`, a registered
# NAME of ai-dev-plugins, so one send from the home directory would have created
# a second entry claiming that name and made `resolve vdm` ambiguous. What such
# a session actually is, is *this machine*, and the OS already knows its name in
# slug form. `LocalHostName` is machine-local BY CONSTRUCTION — it lives in the
# system, not in ~/.claude, which here is a symlink into Dropbox shared by every
# machine the user owns, so the documented `intercom.identity` override cannot
# express "this computer" even in principle.
_intercom_machine_name() {
  local m=""
  command -v scutil >/dev/null 2>&1 && m="$(scutil --get LocalHostName 2>/dev/null || true)"
  [ -n "$m" ] || m="$(hostname -s 2>/dev/null || true)"
  [ -n "$m" ] || m="localhost"
  printf '%s' "$m" | LC_ALL=C tr '[:upper:]' '[:lower:]' \
    | sed -e 's|[^a-z0-9._-]|-|g' -e 's|-\{2,\}|-|g' -e 's|^-||' -e 's|-$||'
}

# True when $PWD is a directory that cannot be a project — the same predicate
# the SessionStart check has always applied (intercom-identity-check.sh), lifted
# here so every caller gets it rather than only the hook.
_intercom_pwd_is_not_a_project() {
  case "$PWD" in
    "$HOME"|"/") return 0 ;;
    *)           return 1 ;;
  esac
}

# Where the identity came from — for `whoami` / the session-start line.
# Prints one of: config | remote | git-toplevel | machine | cwd
#
# `machine` and `cwd` are the two weak sources and they are NOT equivalent:
# `machine` is stable and cannot collide with a project slug by accident, while
# `cwd` is whatever directory the shell happens to sit in. Only the latter is
# refused for implicit registration (see intercom_register --implicit).
intercom_identity_source() {
  local ov=""
  if command -v vdm_config_read >/dev/null 2>&1; then
    ov="$(vdm_config_read intercom identity "" 2>/dev/null)"
  fi
  if [ -n "$ov" ]; then printf 'config'; return 0; fi
  local url
  url="$(intercom_remote_url)"
  if [ -n "$url" ] && _intercom_slug_from_url "$url" >/dev/null 2>&1; then
    printf 'remote'; return 0
  fi
  if git rev-parse --show-toplevel >/dev/null 2>&1; then printf 'git-toplevel'; return 0; fi
  if _intercom_pwd_is_not_a_project; then printf 'machine'; return 0; fi
  printf 'cwd'
}

intercom_identity() {
  if [ -n "${_IC_PLACE_ID:-}" ] && _intercom_place_known; then printf '%s' "${_IC_PLACE_ID%x}"; return 0; fi
  local ov=""
  if command -v vdm_config_read >/dev/null 2>&1; then
    ov="$(vdm_config_read intercom identity "" 2>/dev/null)"
  fi
  if [ -n "$ov" ]; then
    printf '%s' "$ov" | tr '[:upper:]' '[:lower:]'
    return 0
  fi
  local url slug
  url="$(intercom_remote_url)"
  if [ -n "$url" ]; then
    slug="$(_intercom_slug_from_url "$url" 2>/dev/null)"
    if [ -n "$slug" ]; then
      printf '%s' "$slug"
      return 0
    fi
  fi
  local top
  top="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [ -n "$top" ]; then
    basename "$top" | tr '[:upper:]' '[:lower:]'
    return 0
  fi
  if _intercom_pwd_is_not_a_project; then
    _intercom_machine_name
    return 0
  fi
  basename "$PWD" | tr '[:upper:]' '[:lower:]'
}

# ---------------------------------------------------------------------------
# Inbox enumeration. Pending = *.md directly in the inbox dir (non-recursive,
# so _done/ is naturally excluded); README.md is skipped.
# ---------------------------------------------------------------------------

intercom_inbox_dir() {
  local id="${1:-}"
  [ -n "$id" ] || id="$(intercom_identity)"
  printf '%s/%s' "$(intercom_store_root)" "$id"
}

intercom_inbox_list() {
  local dir
  dir="$(intercom_inbox_dir "${1:-}")"
  [ -d "$dir" ] || return 0
  local f base
  for f in "$dir"/*.md; do
    [ -e "$f" ] || continue          # literal glob when no match
    base="${f##*/}"                  # no process per letter: the reminder runs this on every prompt
    if [ "$base" != "README.md" ]; then
      printf '%s\n' "$f"
    fi
  done
}

intercom_inbox_count() {
  intercom_inbox_list "${1:-}" | wc -l | tr -d ' '
}

# intercom_pending_count <identity> — how many letters wait there: a copy sync brought
# back of a letter already closed is a file, not a letter
# (letter-back-after-archive, Sidetrack #1).
intercom_pending_count() {
  local f n=0
  while IFS= read -r f; do
    [ -z "$f" ] || intercom_leftover "$f" || n=$((n + 1))
  done < <(intercom_inbox_list "${1:-}")
  printf '%s\n' "$n"
}

# No offer of an intercom session where mail piles up, any more (vdm 2.82.0,
# crystal intercom-session-no-key): the owner took the project key away
# (2026-11-17) — a letter is routed by its kind, and the sender starts the
# recipient's intercom session wherever vdx can hold it to its machine limit.
# What was here — the backlog count, its threshold, the owner's recorded "no"
# (`mail-declined` in the registry) and the machine view `mail-candidates` —
# served only to offer the key, so it went with the offer.

# ---------------------------------------------------------------------------
# Frontmatter scalar extraction (for `check` listings).
# ---------------------------------------------------------------------------

intercom_fm_field() {
  # Read by the shell itself: `check` asks 13 fields of a letter, and each was a process
  # (crystal intercom-suite-split, #1). The file is opened at every call — a letter taken
  # or closed since the last one is seen as it is now.
  local file="$1" field="$2" l k v b=$' \t'
  [ -f "$file" ] || return 0
  {
    IFS= read -r l || [ -n "$l" ] || return 0
    [ "${l#$'\357\273\277'}" = "---" ] || return 0   # a byte order mark is no part of the line
    while IFS= read -r l || [ -n "$l" ]; do
      [ "$l" != "---" ] || return 0
      case "$l" in *:*) ;; *) continue ;; esac
      k="${l%%:*}"; k="${k#"${k%%[!$b]*}"}"; k="${k%"${k##*[!$b]}"}"
      [ "$k" = "$field" ] || continue
      v="${l#*:}"; v="${v#"${v%%[!$b]*}"}"; v="${v%"${v##*[!$b]}"}"
      v="${v#\"}"; v="${v%\"}"
      printf '%s\n' "$v"
      return 0
    done
  } < "$file"
  return 0
}

# ---------------------------------------------------------------------------
# Letter references — the relay form.
#
# A relay (agent A → B → C) used to travel by each hop pasting the previous
# letter inside its own. Measured on the whole store 2026-09-22: one such relay
# in 318 letters, and it cost 64 KB with two levels of `>` quoting, 288 of 550
# lines being re-transmitted text the last recipient had to read past.
#
# Nothing forced that. The store is ONE machine-level directory and every inbox
# is a sibling, so the previous letter was readable by path the whole time —
# what was missing was a form for naming it. That is all `reply-to:` is: an
# address, not a copy.
#
# A reference is `<identity>/<slug>`, or a bare `<slug>` when it is unambiguous.
# Both the inbox and its `_done/` archive are searched, because a relay's
# previous hop is routinely picked up before the next hop is written.
# ---------------------------------------------------------------------------

intercom_find_letter() {
  local ref="${1:-}" root id slug d f
  [ -n "$ref" ] || return 0
  root="$(intercom_store_root)"
  [ -d "$root" ] || return 0
  case "$ref" in
    */*) id="${ref%%/*}"; slug="${ref##*/}" ;;
    *)   id=""; slug="$ref" ;;
  esac
  slug="${slug%.md}"
  [ -n "$slug" ] || return 0

  if [ -n "$id" ]; then
    for f in "$root/$id/$slug.md" "$root/$id/_done/$slug.md"; do
      [ -f "$f" ] && printf '%s\n' "$f"
    done
    return 0
  fi
  for d in "$root"/*/; do
    [ -d "$d" ] || continue
    [ "$(basename "$d")" = "_registry" ] && continue
    for f in "${d}${slug}.md" "${d}_done/${slug}.md"; do
      [ -f "$f" ] && printf '%s\n' "$f"
    done
  done
}

# Path → `<identity>/<slug>`, the form written into an envelope. A path would
# go stale the moment the letter is picked up (inbox → `_done/`); the reference
# does not, because it is resolved on every read.
intercom_letter_ref() {
  local f="${1:-}" root rel id
  [ -n "$f" ] || return 0
  root="$(intercom_store_root)"
  rel="${f#"$root"/}"
  id="${rel%%/*}"
  [ -n "$id" ] && [ "$id" != "$rel" ] || return 0
  printf '%s/%s\n' "$id" "$(basename "$f" .md)"
}

# Walk back along `reply-to:`, one hop per line: `<ref>\t<path>\t<title>`.
# The chain is DERIVED, never stored: each letter names only its immediate
# predecessor, so there is no list to keep in sync and no way for a stored
# chain to disagree with the letters. A missing link and a cycle are both
# reported rather than silently ending the walk — a chain that stops early
# looks exactly like a chain that was complete.
intercom_chain() {
  local ref="${1:-}" depth=0 seen="" path title
  while [ -n "$ref" ] && [ "$depth" -lt 12 ]; do
    case "|$seen|" in
      *"|$ref|"*) printf '%s\t\t(cycle — this letter is already in the chain)\n' "$ref"; return 0 ;;
    esac
    seen="$seen|$ref"
    path="$(intercom_find_letter "$ref" | sed -n 1p)"
    if [ -z "$path" ]; then
      printf '%s\t\t(missing — no letter with that reference is in the store)\n' "$ref"
      return 0
    fi
    title="$(grep -m1 '^# ' "$path" 2>/dev/null | sed 's/^# //')"
    printf '%s\t%s\t%s\n' "$ref" "$path" "${title:-$ref}"
    ref="$(intercom_fm_field "$path" reply-to)"
    depth=$((depth + 1))
  done
}

# ---------------------------------------------------------------------------
# Name folding. A human says "VDM plugins", "vdm_plugins" or "vdm-plugins" and
# means the same agent; every comparison in the registry goes through this
# fold on BOTH sides. Lowercase (ASCII); runs of whitespace/underscore → "-";
# trim "-". Dots and slashes survive (www.example.org, owner/repo are real names).
#
# ONE implementation, in jq — the bash side calls it rather than restating it.
# A second formulation of the same rule is a second copy of the rule, and a
# copy has nothing to be compared against (docs/model/suite.md, cases 6 and 8).
# Non-ASCII names (Cyrillic etc.) therefore match case-exactly — store them
# lowercase. Without jq there is no directory at all (the registry is JSON), so
# the fallback is the pre-2.21 behaviour: plain lowercase, canonical routing.
# ---------------------------------------------------------------------------

_INTERCOM_JQ_FOLD='def fold: (tostring | ascii_downcase | gsub("[ \t_]+"; "-") | sub("^-+"; "") | sub("-+$"; ""));'
# Order-preserving dedupe (jq's `unique` sorts, and the FIRST name the user
# gave is the primary one).
_INTERCOM_JQ_UNIQ='def uniq_ord: reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);'

# The entry's checkouts that are paths: absolute ones. A registration outside git
# recorded "" until vdm 2.107.11, and whoever resolved it got its own working
# directory — one agent's inbox passed for another's (2026-12-08). Every reader and
# the writer of `.paths` take them from here.
_INTERCOM_JQ_PATHS='def abs_paths: ((.paths // []) | map(select(type == "string" and startswith("/"))));'

_intercom_fold() {
  # Folded already, a dash at neither end: the answer is the text itself.
  case "$1" in -*|*-) ;; *) if _intercom_is_plain "$1" && command -v jq >/dev/null 2>&1; then printf '%s\n' "$1"; return 0; fi ;; esac
  if command -v jq >/dev/null 2>&1; then
    jq -rn --arg s "$1" "$_INTERCOM_JQ_FOLD"' $s | fold' 2>/dev/null
  else
    printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
  fi
}

# Human names are STORED lowercased (ASCII) + trimmed, inner whitespace
# collapsed to one space so they read well in listings; matching still goes
# through the fold above.
_intercom_norm_name() {
  if command -v jq >/dev/null 2>&1; then
    jq -rn --arg s "$1" '$s | ascii_downcase | gsub("^[ \t]+|[ \t]+$"; "") | gsub("[ \t]+"; " ")' 2>/dev/null
  else
    printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
  fi
}

# ---------------------------------------------------------------------------
# Registry read helpers. All fail open (empty output) without jq or entry.
# ---------------------------------------------------------------------------

intercom_registry_file() { printf '%s/%s.json' "$(intercom_registry_dir)" "$1"; }

# Every entry file of the registry, one path per line — never a sync conflict
# copy. The store is synced between the user's machines, and when two of them
# edit one entry at once Syncthing keeps the losing side beside it as
# `<id>.sync-conflict-<date>-<time>-<device>.json`. Read as an entry, such a
# copy claims every name of the original, and each of those names turns
# ambiguous: on 2026-10-03 ten copies made `resolve vdm` exit 3 and put ten
# phantom agents into `directory`. The copy holds no fact the entry lacks — the
# ten differed from theirs only in `.updated`. Every reader that enumerates the
# registry goes through here; reading one entry by identity needs no filter.
_intercom_registry_files() {
  local regdir rf
  regdir="$(intercom_registry_dir)"
  [ -d "$regdir" ] || return 0
  for rf in "$regdir"/*.json; do
    [ -e "$rf" ] || continue
    case "${rf##*/}" in *.sync-conflict-*) continue ;; esac
    printf '%s\n' "$rf"
  done
}

# intercom_registry_get <identity> <jq-filter>  → raw output of the filter
intercom_registry_get() {
  local rf
  rf="$(intercom_registry_file "$1")"
  command -v jq >/dev/null 2>&1 || return 0
  [ -f "$rf" ] || return 0
  jq -r "$2" "$rf" 2>/dev/null
}

# intercom_registry_repair [<identity>] — drop from an entry the paths that are not
# paths. For the places that register nobody but do name an agent already there:
# the home directory at a session start, a bare directory. An entry with nothing to
# drop is not written.
intercom_registry_repair() {
  local id="${1:-}" rf new
  command -v jq >/dev/null 2>&1 || return 0
  [ -n "$id" ] || id="$(intercom_identity)"
  rf="$(intercom_registry_file "$id")"
  [ -f "$rf" ] || return 0
  new="$(jq --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" "$_INTERCOM_JQ_PATHS"'
      abs_paths as $ok
      | if $ok == (.paths // []) then empty else .paths = $ok | .updated = $now end
    ' "$rf" 2>/dev/null)" && [ -n "$new" ] && _intercom_replace "$rf" "$new"
  return 0
}

# Comma-joined list of the parts a registration still lacks. Empty = complete.
# "Complete" = at least one human name AND a description: the canonical id and
# the auto-aliases are always there, but they are the names a MACHINE derives —
# the user says "vdm", and nothing derived from a remote URL will ever say that.
intercom_registration_missing() {
  local id="${1:-}" rf
  [ -n "$id" ] || id="$(intercom_identity)"
  rf="$(intercom_registry_file "$id")"
  if ! command -v jq >/dev/null 2>&1; then printf ''; return 0; fi
  if [ ! -f "$rf" ]; then printf 'registration'; return 0; fi
  jq -r '
    [ (if ((.names // []) | length) == 0 then "names" else empty end),
      (if ((.description // "") | length) == 0 then "description" else empty end) ]
    | join(", ")
  ' "$rf" 2>/dev/null
}

# Remote mismatch = this clone's origin is neither the registered primary remote
# nor one of the confirmed `remotes`. Prints the registered primary and returns
# 0 when there IS a mismatch; returns 1 (prints nothing) when all is well.
# A mismatch is either a real inbox collision (two different projects share a
# slug — set a distinct intercom.identity in one) or the same project under a
# second remote (working clone vs marketplace clone — confirm with
# `register --same-project`). The registry cannot tell which; the user can.
intercom_remote_mismatch() {
  local id="${1:-}" url rf
  [ -n "$id" ] || id="$(intercom_identity)"
  url="$(intercom_remote_url)"
  [ -n "$url" ] || return 1
  rf="$(intercom_registry_file "$id")"
  command -v jq >/dev/null 2>&1 || return 1
  [ -f "$rf" ] || return 1
  local primary
  primary="$(jq -r --arg u "$url" '
    if ((.remote // "") == "") then ""
    elif (.remote == $u) then ""
    elif ((.remotes // []) | any(. == $u)) then ""
    else .remote end
  ' "$rf" 2>/dev/null)"
  [ -n "$primary" ] || return 1
  printf '%s' "$primary"
  return 0
}

# ---------------------------------------------------------------------------
# Registry (DL #6): self-maintained who-is-who so a sender can address a
# project by any alias. Needs jq; fails open (routing by canonical still works).
#
#   intercom_register [--explicit] [--name N]... [--describe D] [--role R]... [--same-project]
#
# Implicit by default: an identity resting on nothing but the directory's name
# is not registered. `--explicit` — the `register` subcommand, the one gesture
# that asserts "this is a project" — lifts that. The default is the guarded side
# on purpose: the guard was once opt-in, and the one caller that forgot the flag
# (the session-start hook) turned scratch directories and a plugin's cache folder
# into agents (vdx, 2026-09-28). A new caller is now safe without knowing.
#
# Mechanical part (always): identity, remote(s), auto-aliases, paths, timestamps.
# Human part (only when asked): names + description — the part the session-start
# check nags about until it is present. Returns 1 without writing when a
# requested name already routes to a DIFFERENT project (ambiguity is the one
# thing a directory must never contain).
# ---------------------------------------------------------------------------

# _intercom_need_value <flag> <args-left> — a value flag must have a value.
#
# Every option parser here used to read `--x) v="${2:-}"; shift 2`. With the
# flag as the LAST argument, `shift 2` has one argument to shift, shifts none,
# returns non-zero — and the loop sees the same flag again, forever. Measured
# 2026-09-24: `send <to> <slug> --title` hung until killed. A typo must not
# freeze the caller's shell; it gets a refusal naming the flag.
_intercom_need_value() {
  [ "$2" -ge 2 ] && return 0
  printf 'intercom: %s needs a value.\n' "$1" >&2
  return 1
}

# _intercom_flag_value <flag> <args-left> <value> — the same for a command that writes
# the directory, where the next flag is no value either: `register --describe
# --same-project` stored `--same-project` as the description. A value that does
# begin with a dash goes as `<flag>=<value>`.
_intercom_flag_value() {
  _intercom_need_value "$1" "$2" || return 1
  case "$3" in
    --*) printf 'intercom: %s needs a value, and %s is an option — nothing written. A value that begins with a dash: %s=<value>\n' "$1" "$3" "$1" >&2
         return 1 ;;
  esac
  return 0
}

# _intercom_unknown_option <command> <option> <usage> — a word that begins with a dash
# is never taken for a text, a name or a role: `describe --help` stored `--help` as
# the project's description (2026-12-17). After `--` it is.
_intercom_unknown_option() {
  printf 'intercom: %s: unknown option %s — nothing written. Usage: intercom %s   (a value that begins with a dash goes after --)\n' "$1" "$2" "$3" >&2
}

# The agent the last names/roles/describe edit was about, for the caller's report.
_INTERCOM_EDITED=""

intercom_register() {
  command -v jq >/dev/null 2>&1 || return 0
  local same_project=0 implicit=1 desc="" names=() roles=() n
  while [ $# -gt 0 ]; do
    case "$1" in
      --role)          _intercom_flag_value "$1" $# "${2:-}" || return 2
                       _intercom_role_check "$2" || return 2; roles+=("$2"); shift 2 ;;
      --role=*)        _intercom_role_check "${1#--role=}" || return 2; roles+=("${1#--role=}"); shift ;;
      --name)          _intercom_flag_value "$1" $# "${2:-}" || return 2
                       n="$(_intercom_norm_name "$2")"; [ -n "$n" ] && names+=("$n"); shift 2 ;;
      --name=*)        n="$(_intercom_norm_name "${1#--name=}")"; [ -n "$n" ] && names+=("$n"); shift ;;
      --describe)      _intercom_flag_value "$1" $# "${2:-}" || return 2; desc="$2"; shift 2 ;;
      --describe=*)    desc="${1#--describe=}"; shift ;;
      --same-project)  same_project=1; shift ;;
      --implicit)      implicit=1; shift ;;   # the default; kept so old callers read the same
      --explicit)      implicit=0; shift ;;
      # Refused before the registry is touched: `--nmae X` used to register
      # without the name and report success.
      *)               printf 'intercom: register: unknown option %s — nothing written. Usage: intercom register [--name N]... [--describe D] [--role R]... [--same-project]\n' "$1" >&2
                       return 2 ;;
    esac
  done

  # Registration rides along on `check` / `send` / `claim` — the natural "I
  # exist" moments — and those run from whatever directory the shell is in, not
  # from a project the user chose. When the identity rests on nothing sturdier
  # than that basename, riding along is how the directory acquires agents named
  # after a version folder or a browser profile. Explicit `register` stays the
  # way to say "this really is a project"; it is the only gesture that carries
  # the assertion.
  if [ "$implicit" -eq 1 ] && [ "$(intercom_identity_source)" = "cwd" ]; then
    intercom_registry_repair
    return 0
  fi

  local id
  id="$(intercom_identity)"
  [ -n "$id" ] || return 0

  # The identity itself can collide with a human NAME another agent already
  # owns, and that direction is worse than a name clash: `intercom_resolve_target`
  # answers from `<registry>/<input>.json` before it ever looks at names, so the
  # new entry does not merely tie — it WINS, and silently takes over routing
  # that used to work. Refuse before writing anything.
  local id_owner id_rc=0
  id_owner="$(intercom_resolve_target "$id" 2>/dev/null)"; id_rc=$?
  if [ "$id_rc" -eq 0 ] && [ -n "$id_owner" ] && [ "$id_owner" != "$id" ]; then
    printf 'intercom: ✗ identity "%s" is already a NAME of `%s` — refusing to register.\n' "$id" "$id_owner" >&2
    printf '          Registering it would hijack `intercom send %s ...`, which today reaches `%s`.\n' "$id" "$id_owner" >&2
    printf '          Set a distinct intercom.identity in .claude/vdm-plugins.json, or work from the project directory.\n' >&2
    return 1
  fi

  # A registration that rides along fails in silence; one that was asked for says so.
  _intercom_not_registered() {
    [ "$implicit" -eq 0 ] || return 0
    printf 'intercom: ✗ not registered — cannot read or write its entry in %s\n' "$regdir" >&2
    return 1
  }
  local regdir regfile url top basename_alias ownerrepo now new base aliasjson namesjson
  regdir="$(intercom_registry_dir)"
  mkdir -p "$regdir" 2>/dev/null || { _intercom_not_registered; return $?; }
  regfile="$regdir/$id.json"
  url="$(intercom_remote_url)"

  # A human name must route to exactly one project. Refuse (before writing
  # anything) if any requested name is already an exact match elsewhere.
  local other rc=0
  for n in "${names[@]+"${names[@]}"}"; do
    other="$(intercom_resolve_target "$n" 2>/dev/null)"; rc=$?
    if [ "$rc" -eq 0 ] && [ -n "$other" ] && [ "$other" != "$id" ]; then
      printf 'intercom: ✗ name "%s" already routes to `%s` — a name must point to exactly one agent.\n' "$n" "$other" >&2
      printf '          Remove it there first (intercom names rm --for %s %s) or pick another name.\n' "$other" "$(intercom_sq "$n")" >&2
      return 1
    elif [ "$rc" -eq 3 ]; then
      printf 'intercom: ✗ name "%s" is already ambiguous in the directory (intercom resolve %s).\n' "$n" "$(intercom_sq "$n")" >&2
      return 1
    fi
  done
  # …and a role to one agent (see the Roles block below).
  for n in "${roles[@]+"${roles[@]}"}"; do
    _intercom_role_free "$n" "$id" || return 1
  done

  # Collision / second-remote detection (Sidetrack #4, refined in v2.21.0):
  # warn while this clone's remote is unconfirmed; `--same-project` confirms it.
  local add_remote='[]' mismatch=""
  if [ -n "$url" ]; then
    mismatch="$(intercom_remote_mismatch "$id" 2>/dev/null || true)"
    if [ -z "$mismatch" ] || [ "$same_project" -eq 1 ]; then
      add_remote="$(printf '%s' "$url" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
    else
      printf 'intercom: ⚠️  identity "%s" is registered under a different remote:\n' "$id" >&2
      printf '            registered: %s\n            this clone: %s\n' "$mismatch" "$url" >&2
      printf '            Same project (mirror / marketplace clone)? → intercom register --same-project\n' >&2
      printf '            Different project sharing the slug?        → set a distinct intercom.identity\n' >&2
      printf '            (.claude/vdm-plugins.json) in one of them so they stop sharing inbox `%s`.\n' "$id" >&2
    fi
  fi

  top="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [ -n "$top" ]; then
    basename_alias="$(basename "$top" | tr '[:upper:]' '[:lower:]')"
  elif _intercom_pwd_is_not_a_project; then
    # $HOME has a basename like any directory, and here it is `vdm`. Guarding
    # only the identity moved the collision into `aliases`, which resolve just
    # as well — the first version of this fix passed four acceptance criteria
    # and broke the fifth exactly this way.
    basename_alias=""
  else
    basename_alias="$(basename "$PWD" | tr '[:upper:]' '[:lower:]')"
  fi
  ownerrepo="$(_intercom_owner_repo_from_url "$url" 2>/dev/null || true)"

  # The checkout to record: git's toplevel. Outside git, the directory itself — where
  # it is the project, by an explicit register or by its config. Never the home
  # directory: every unregistered folder below it would then belong to the machine's
  # agent (_intercom_owner_of), and its intercom session would be started there. Nor a
  # place inside .git, where the remote answers and the toplevel does not.
  local checkout="$top"
  if [ -z "$checkout" ] && ! _intercom_pwd_is_not_a_project; then
    case "$(intercom_identity_source)" in cwd|config) checkout="$(pwd -P)" ;; esac
  fi
  # A name in a config or at the end of a remote is the folder's own word. By being
  # opened it may start an entry; to an agent already there it adds itself — its path
  # and its remote — only when that entry knows the remote, or by an explicit register:
  # `role --path` leads to a program that is run (push reviews, 2026-12-25). Where the
  # path is recorded already, it is that agent's own checkout.
  if [ "$implicit" -eq 1 ] && [ -f "$regfile" ] && ! jq -e --arg u "$url" --arg p "$checkout" \
      "$_INTERCOM_JQ_PATHS"'($u != "" and ([.remote] + (.remotes // []) | any(. == $u)))
      or ($p != "" and (abs_paths | any(. == $p)))' "$regfile" >/dev/null 2>&1; then
    checkout=""; url=""; add_remote='[]'; ownerrepo=""; basename_alias=""
  fi

  # An alias is machine-derived guesswork, not something the user asked for, so
  # one that already routes elsewhere is dropped rather than refused: a clone
  # sitting in a directory that happens to share another agent's name is the
  # user's filesystem, not their intent. Names get the opposite treatment above
  # (hard refusal) because a name IS the intent.
  _intercom_alias_is_free() {
    local a="$1" owner rc=0
    owner="$(intercom_resolve_target "$a" 2>/dev/null)"; rc=$?
    [ "$rc" -eq 0 ] && [ -n "$owner" ] && [ "$owner" != "$id" ] && return 1
    [ "$rc" -eq 3 ] && return 1
    return 0
  }

  local aliases=()
  if [ -n "$basename_alias" ] && [ "$basename_alias" != "$id" ] \
     && _intercom_alias_is_free "$basename_alias"; then
    aliases+=("$basename_alias")
  fi
  if [ -n "$ownerrepo" ] && [ "$ownerrepo" != "$id" ] \
     && _intercom_alias_is_free "$ownerrepo"; then
    aliases+=("$ownerrepo")
  fi
  aliasjson='[]'
  if [ "${#aliases[@]}" -gt 0 ]; then
    aliasjson="$(printf '%s\n' "${aliases[@]}" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
  fi
  namesjson='[]'
  if [ "${#names[@]}" -gt 0 ]; then
    namesjson="$(printf '%s\n' "${names[@]}" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
  fi
  local rolesjson='[]'
  if [ "${#roles[@]}" -gt 0 ]; then
    rolesjson="$(printf '%s\n' "${roles[@]}" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
  fi

  now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
  base='{}'
  [ -f "$regfile" ] && base="$(cat "$regfile" 2>/dev/null || echo '{}')"
  # An entry that would change in nothing but its stamp is left alone: the jq
  # program prints nothing, and an empty result is not written. This runs at
  # every session start, check and send, on every machine the store is synced
  # to, and rewriting an unchanged entry was how two machines came to edit one
  # file at once (see _intercom_registry_files). `.updated` is therefore the
  # time of the last change, which is all its name ever claimed.
  new="$(printf '%s' "$base" | jq \
      --arg id "$id" \
      --arg remote "$url" \
      --arg path "$checkout" \
      --arg now "$now" \
      --arg desc "$desc" \
      --argjson newaliases "$aliasjson" \
      --argjson newnames "$namesjson" \
      --argjson newroles "$rolesjson" \
      --argjson addremote "$add_remote" "$_INTERCOM_JQ_UNIQ$_INTERCOM_JQ_PATHS"'
      . as $old
      | .identity    = $id
      | .registered  = (.registered // $now)
      | .remote      = (if ((.remote // "") == "") then (if $remote == "" then null else $remote end) else .remote end)
      | .remotes     = (((.remotes // []) + (if .remote then [.remote] else [] end) + $addremote) | uniq_ord)
      | .aliases     = (((.aliases // []) + $newaliases) | uniq_ord)
      | .names       = (((.names // []) + $newnames) | uniq_ord)
      | .description = (if $desc == "" then (.description // "") else $desc end)
      | .paths       = ((abs_paths + (if $path == "" then [] else [$path] end)) | uniq_ord)
      | (if ($newroles | length) > 0 then .roles = (((.roles // []) + $newroles) | uniq_ord) else . end)
      | if del(.updated) == ($old | del(.updated)) then empty else .updated = $now end
    ' 2>/dev/null)" || { _intercom_not_registered; return $?; }
  [ -z "$new" ] || _intercom_replace "$regfile" "$new" || { _intercom_not_registered; return $?; }
}

# _intercom_entry_put <entry> <text> — an edited entry in its place, or a word that it is not.
_intercom_entry_put() {
  _intercom_replace "$1" "$2" && return 0
  printf 'intercom: ✗ nothing written — cannot write %s\n' "$1" >&2
  return 1
}

# Edit the human names of a registration (own by default, or --for <identity>).
#   intercom_names_edit add|rm [--for <id>] <name>...
# Returns 1 on an unknown --for target or a name that routes elsewhere.
intercom_names_edit() {
  command -v jq >/dev/null 2>&1 || { printf 'intercom: names editing needs jq.\n' >&2; return 1; }
  local op="${1:-}"; [ $# -gt 0 ] && shift
  local id="" names=() n rest=0
  while [ $# -gt 0 ]; do
    if [ "$rest" -eq 1 ]; then n="$(_intercom_norm_name "$1")"; [ -n "$n" ] && names+=("$n"); shift; continue; fi
    case "$1" in
      --)      rest=1; shift ;;
      --for)   _intercom_need_value "$1" $# || return 2; id="$(_intercom_fold "$2")"; shift 2 ;;
      --for=*) id="$(_intercom_fold "${1#--for=}")"; shift ;;
      -*)      _intercom_unknown_option "names $op" "$1" "names add|rm [--for <identity>] '<name>'..."; return 2 ;;
      *)       n="$(_intercom_norm_name "$1")"; [ -n "$n" ] && names+=("$n"); shift ;;
    esac
  done
  [ -n "$id" ] || id="$(intercom_identity)"
  _INTERCOM_EDITED="$id"
  local rf
  rf="$(intercom_registry_file "$id")"
  if [ ! -f "$rf" ]; then
    printf 'intercom: ✗ no registered agent `%s` (intercom directory lists them).\n' "$id" >&2
    return 1
  fi
  [ "${#names[@]}" -gt 0 ] || { printf 'intercom: names %s: no names given.\n' "$op" >&2; return 1; }

  if [ "$op" = "add" ]; then
    local other rc
    for n in "${names[@]}"; do
      other="$(intercom_resolve_target "$n" 2>/dev/null)"; rc=$?
      if [ "$rc" -eq 0 ] && [ -n "$other" ] && [ "$other" != "$id" ]; then
        printf 'intercom: ✗ name "%s" already routes to `%s` — remove it there first (intercom names rm --for %s %s).\n' "$n" "$other" "$other" "$(intercom_sq "$n")" >&2
        return 1
      elif [ "$rc" -eq 3 ]; then
        printf 'intercom: ✗ name "%s" is already ambiguous in the directory.\n' "$n" >&2
        return 1
      fi
    done
  fi

  local namesjson new now
  namesjson="$(printf '%s\n' "${names[@]}" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
  local prog
  case "$op" in
    add) prog="$_INTERCOM_JQ_UNIQ"'.names = (((.names // []) + $n) | uniq_ord) | .updated = $now' ;;
    rm)  prog="$_INTERCOM_JQ_FOLD"' ($n | map(fold)) as $drop | .names = ((.names // []) | map(select((fold) as $f | ($drop | index($f)) == null))) | .updated = $now' ;;
    *)   printf 'intercom: names: unknown op "%s" (add|rm).\n' "$op" >&2; return 1 ;;
  esac
  new="$(jq --argjson n "$namesjson" --arg now "$now" "$prog" "$rf" 2>/dev/null)" && [ -n "$new" ] || return 1
  _intercom_entry_put "$rf" "$new"
}

# intercom_filed_but_pending
#
# Prints, one slug per line, every message still sitting in this repo's inbox
# whose brief has ALREADY been filed into a crystal — i.e. a copy of it exists
# under `<crystal-root>/<slug>/references/` carrying the same envelope `slug:`.
#
# The gap this closes. Archiving a consumed brief (`pickup`) is a separate
# gesture with nothing comparing it against anything, so a brief can be worked
# to completion — code shipped, reply sent — and still read as pending to the
# next session. Observed here 2026-09-11 on `intercom-home-guard-missing`: fully
# closed, answered, and found in the inbox only by a manual sweep at the end.
#
# Why the envelope `slug:` and not the filename: a brief is routinely RENAMED on
# the way into `references/` (this repo holds `intercom-brief-executor.md`
# twice, for two different briefs). The frontmatter survives the rename, so it
# is the only join key that actually joins. Files without an `intercom:` header
# are other kinds of reference and are skipped.
#
# Cost, and the order below is that cost. The EMPTY INBOX is checked first and
# costs one glob on one directory — which is the common case, and it exits before
# resolving crystal roots at all. That matters because root resolution scans for
# `tasks/` directories, `crystal-hydrate.sh` already pays for it at the same
# SessionStart, and the two hooks are separate processes so the memo is not
# shared. Only when something is actually pending does this walk
# `<root>/*/references/*.md` — bounded by the number of crystals, never by the
# size of the tree. A tree walk here would repeat a mistake this repo has already
# paid for (docs/tasks/crystal-capture-hook-timeout).
#
# Fails open: no crystal resolver, no roots, no inbox — print nothing.
intercom_filed_but_pending() {
  command -v resolve_crystal_roots >/dev/null 2>&1 || return 0
  local id="${1:-}"
  [ -n "$id" ] || id="$(intercom_identity 2>/dev/null)"
  [ -n "$id" ] || return 0

  local pending
  pending="$(intercom_inbox_list "$id" 2>/dev/null)" || return 0
  [ -n "$pending" ] || return 0

  local roots ref filed="" s
  roots="$(resolve_crystal_roots 2>/dev/null)" || return 0
  [ -n "$roots" ] || return 0

  # One pass over the reference files; collect "<slug>\t<path>" for each.
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    for ref in "$root"/*/references/*.md; do
      [ -f "$ref" ] || continue
      grep -q '^intercom: ' "$ref" 2>/dev/null || continue
      s="$(sed -n 's/^slug:[[:space:]]*//p' "$ref" 2>/dev/null | head -1)"
      [ -n "$s" ] && filed="${filed}${s}	${ref}
"
    done
  done <<<"$roots"
  [ -n "$filed" ] || return 0

  # Output is "<slug>\t<where it is filed>" so the caller can name the file
  # without searching for it a second time.
  local p base hit
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    base="$(basename "$p" .md)"
    hit="$(awk -F'\t' -v s="$base" '$1 == s { print $2; exit }' <<<"$filed")"
    [ -n "$hit" ] && printf '%s\t%s\n' "$base" "$hit"
  done <<<"$pending"
  return 0
}

# intercom_describe_edit [--for <identity>] <text>
#
# Symmetric with intercom_names_edit. Descriptions are normally written by the
# agent about itself (`register --describe`), and that stays the preferred path:
# the one line that says what a repo is, is a thing the repo knows. `--for`
# exists because the alternative does not scale — a directory of a dozen agents
# cannot be completed without opening a session in each of a dozen repositories,
# and until it is completed the listing cannot tell an unfinished onboarding
# from an accidental entry.
#
# A text that addresses an agent is refused: `describe <agent>` is asked as a
# question, the way `resolve` is, and it used to answer by making that agent's name
# the asker's own description (2026-12-05). Words left over are refused as well: an
# unquoted text used to be stored as its first word.
intercom_describe_edit() {
  command -v jq >/dev/null 2>&1 || { printf 'intercom: describe needs jq.\n' >&2; return 1; }
  local id="" desc="" words=0 rest=0
  while [ $# -gt 0 ]; do
    if [ "$rest" -eq 1 ]; then desc="$1"; words=$((words + 1)); shift; continue; fi
    case "$1" in
      --)      rest=1; shift ;;
      --for)   _intercom_need_value "$1" $# || return 2; id="$(_intercom_fold "$2")"; shift 2 ;;
      --for=*) id="$(_intercom_fold "${1#--for=}")"; shift ;;
      -*)      _intercom_unknown_option describe "$1" "describe [--for <identity>] '<one-liner>'"; return 2 ;;
      *)       desc="$1"; words=$((words + 1)); shift ;;
    esac
  done
  if [ "$words" -gt 1 ]; then
    printf 'intercom: describe: %s words where one text goes — nothing written. Put it in single quotes: intercom describe '"'"'<one-liner>'"'"'\n' "$words" >&2
    return 2
  fi
  [ -n "$id" ] || id="$(intercom_identity)"
  _INTERCOM_EDITED="$id"
  local rf
  rf="$(intercom_registry_file "$id")"
  if [ ! -f "$rf" ]; then
    printf 'intercom: ✗ no registered agent `%s` (intercom directory lists them).\n' "$id" >&2
    return 1
  fi
  [ -n "${desc//[[:space:]]/}" ] || { printf 'intercom: describe: no text given.\n' >&2; return 1; }
  local other rc=0
  other="$(intercom_resolve_target "$desc" 2>/dev/null)" || rc=$?
  if [ "$rc" -ne 2 ]; then
    printf 'intercom: ✗ "%s" is an agent, not a description — nothing written.\n' "$desc" >&2
    [ -z "$other" ] || intercom_directory_line "$other" >&2
    printf '   Its checkout: intercom directory -v. Which agent a name addresses: intercom resolve %s\n' "$(intercom_sq "$desc")" >&2
    return 1
  fi

  local new now
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
  new="$(jq --arg d "$desc" --arg now "$now" '.description = $d | .updated = $now' "$rf" 2>/dev/null)" && [ -n "$new" ] || return 1
  _intercom_entry_put "$rf" "$new"
}

# ---------------------------------------------------------------------------
# Roles (docs/tasks/intercom-agent-roles, DL #2).
#
# The directory keeps ONE role: `access-layer` — the agent through which the
# user's projects reach external systems, and whose `hq <project root>` command
# says which project is whose HQ. The plugin finds that agent BY ROLE, so that
# neither its name nor the path of one machine is written into code that ships.
#
# Why its own entry declares it: nothing else on disk says who the access layer
# is, and the access layer cannot be asked before it is found. No prohibition
# rests on this role — only where a question is sent. HQ and hand are NOT roles
# here: the access layer keeps them and answers for them, and a copy in the
# directory would be the same fact in a second place, guarded against the first
# — `comms.hq` was removed for exactly that on 2026-10-02. Descriptive roles
# (product, executor) are not kept either: no line of code reads them.
#
# A role has one holder, as a name routes to one agent: every consumer needs
# exactly one place to ask, so a second claim is refused when it is made rather
# than discovered as an ambiguity when someone asks.
# ---------------------------------------------------------------------------

INTERCOM_ROLES="access-layer"

# _intercom_role_check <role> — 0 when the directory keeps <role>; otherwise
# says what it keeps and who answers for HQ and hand, and returns 1.
_intercom_role_check() {
  case " $INTERCOM_ROLES " in *" $1 "*) return 0 ;; esac
  printf 'intercom: ✗ "%s" is not a role the directory keeps — it keeps one: %s.\n' "$1" "$INTERCOM_ROLES" >&2
  printf '          HQ and hand are answered by the access layer: "<its checkout>/bin/<its identity>" hq <project root>.\n' >&2
  return 1
}

# intercom_role_holders <role> — the identities whose entry declares <role>,
# one per line, sync conflict copies excluded.
intercom_role_holders() {
  command -v jq >/dev/null 2>&1 || return 0
  local files=() rf
  while IFS= read -r rf; do
    files+=("$rf")
  done < <(_intercom_registry_files)
  [ "${#files[@]}" -gt 0 ] || return 0
  jq -r --arg r "$1" 'select((.roles // []) | any(.[]; . == $r)) | .identity // empty' "${files[@]}" 2>/dev/null
}

# intercom_role_resolve <role> — prints the holder(s); returns
#   0 = exactly one holder, 2 = none, 3 = several (all printed).
intercom_role_resolve() {
  local holders n=0
  holders="$(intercom_role_holders "$1")"
  [ -n "$holders" ] && n="$(printf '%s\n' "$holders" | grep -c '.')"
  [ "$n" -gt 0 ] || return 2
  printf '%s\n' "$holders"
  [ "$n" -eq 1 ] && return 0
  return 3
}

# _intercom_role_free <role> <identity> — 0 when nobody but <identity> holds it;
# otherwise names the holder and returns 1.
_intercom_role_free() {
  local h
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    [ "$h" = "$2" ] && continue
    printf 'intercom: ✗ role "%s" is already held by `%s` — a role has one holder.\n' "$1" "$h" >&2
    printf '          Drop it there first (intercom roles rm --for %s %s).\n' "$h" "$1" >&2
    return 1
  done <<<"$(intercom_role_holders "$1")"
  return 0
}

# intercom_roles_edit add|rm [--for <identity>] <role>...
# Symmetric with intercom_names_edit: an agent declares its own role, and
# `--for` lets the directory be completed without a session in that repository.
intercom_roles_edit() {
  command -v jq >/dev/null 2>&1 || { printf 'intercom: roles editing needs jq.\n' >&2; return 1; }
  local op="${1:-}"; [ $# -gt 0 ] && shift
  local id="" roles=() r rest=0
  while [ $# -gt 0 ]; do
    if [ "$rest" -eq 1 ]; then roles+=("$1"); shift; continue; fi
    case "$1" in
      --)      rest=1; shift ;;
      --for)   _intercom_need_value "$1" $# || return 2; id="$(_intercom_fold "$2")"; shift 2 ;;
      --for=*) id="$(_intercom_fold "${1#--for=}")"; shift ;;
      -*)      _intercom_unknown_option "roles $op" "$1" "roles add|rm [--for <identity>] <role>..."; return 2 ;;
      *)       roles+=("$1"); shift ;;
    esac
  done
  case "$op" in add|rm) ;; *) printf 'intercom: roles: unknown op "%s" (add|rm).\n' "$op" >&2; return 1 ;; esac
  [ "${#roles[@]}" -gt 0 ] || { printf 'intercom: roles %s: no role given.\n' "$op" >&2; return 1; }
  [ -n "$id" ] || id="$(intercom_identity)"
  _INTERCOM_EDITED="$id"
  local rf
  rf="$(intercom_registry_file "$id")"
  if [ ! -f "$rf" ]; then
    printf 'intercom: ✗ no registered agent `%s` (intercom directory lists them).\n' "$id" >&2
    return 1
  fi
  for r in "${roles[@]}"; do
    _intercom_role_check "$r" || return 1
    if [ "$op" = "add" ]; then
      _intercom_role_free "$r" "$id" || return 1
    fi
  done
  local rolesjson new now prog
  rolesjson="$(printf '%s\n' "${roles[@]}" | jq -Rn '[inputs]' 2>/dev/null || echo '[]')"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
  case "$op" in
    add) prog="$_INTERCOM_JQ_UNIQ"'.roles = (((.roles // []) + $r) | uniq_ord)' ;;
    rm)  prog='.roles = ((.roles // []) | map(select(. as $x | ($r | index($x)) == null)))
               | if (.roles | length) == 0 then del(.roles) else . end' ;;
  esac
  # Same rule as intercom_register: an entry that would not change is not written.
  new="$(jq --argjson r "$rolesjson" --arg now "$now" '. as $old | '"$prog"' | if . == $old then empty else .updated = $now end' "$rf" 2>/dev/null)" || return 1
  [ -z "$new" ] || _intercom_entry_put "$rf" "$new"
}

# intercom_unregister <identity> [--force]
#
# Removes ONE registry entry. Never a sweep: an entry that turns out to be real
# is not recoverable from the listing it disappeared from, and the sender who
# addressed it gets "no agent is registered as …" — which reads as a typo, not
# as a deletion. So removal is per-item and refuses anything that looks alive.
#
# A human NAME is the strong signal of alive: names exist only because someone
# said them. `--force` is there for the case where the user is removing an entry
# they themselves just named by mistake.
#
# The inbox is left alone. Messages are data, and an inbox without an agent is
# already a recognised state — `directory` lists it and `claim` recovers it.
intercom_unregister() {
  command -v jq >/dev/null 2>&1 || { printf 'intercom: unregister needs jq.\n' >&2; return 1; }
  local id="" force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      -*)      _intercom_unknown_option unregister "$1" "unregister <identity> [--force]"; return 2 ;;
      *)       [ -z "$id" ] || { printf 'intercom: unregister: one at a time — nothing removed.\n' >&2; return 2; }
               id="$(_intercom_fold "$1")"; shift ;;
    esac
  done
  [ -n "$id" ] || { printf 'intercom: unregister: which agent? (intercom directory lists them)\n' >&2; return 1; }

  local rf
  rf="$(intercom_registry_file "$id")"
  if [ ! -f "$rf" ]; then
    printf 'intercom: ✗ no registered agent `%s` — nothing to remove.\n' "$id" >&2
    return 1
  fi

  local nm
  nm="$(jq -r '(.names // []) | join(", ")' "$rf" 2>/dev/null || echo "")"
  if [ -n "$nm" ] && [ "$force" -eq 0 ]; then
    printf 'intercom: ✗ `%s` is addressed by name: %s\n' "$id" "$nm" >&2
    printf '          Someone reaches this agent that way; removing the entry breaks it silently.\n' >&2
    printf '          Drop the names first (intercom names rm --for %s '"'"'<name>'"'"'), or pass --force.\n' "$id" >&2
    return 1
  fi

  local pending
  pending="$(intercom_inbox_count "$id" 2>/dev/null || echo 0)"
  rm -f "$rf" 2>/dev/null || { printf 'intercom: ✗ could not remove %s\n' "$rf" >&2; return 1; }
  printf 'intercom: ✓ removed `%s` from the directory.\n' "$id"
  if [ "${pending:-0}" -gt 0 ] 2>/dev/null; then
    printf '           Its inbox still holds %s message(s) and now lists as an unclaimed inbox.\n' "$pending"
  fi
}

# ---------------------------------------------------------------------------
# Target resolution. One jq pass over the whole registry classifies every
# agent against the folded input:
#   exact   — input equals identity / alias / name (after fold)
#   partial — input is a substring of one of those (or of the description),
#             or a name ≥3 chars is a substring of the input
# Lines: "<kind>\t<identity>", registry order.
# ---------------------------------------------------------------------------

_intercom_match() {
  local t="$1"
  command -v jq >/dev/null 2>&1 || return 0
  local files=() rf
  while IFS= read -r rf; do
    files+=("$rf")
  done < <(_intercom_registry_files)
  [ "${#files[@]}" -gt 0 ] || return 0
  jq -r -s --arg t "$t" "$_INTERCOM_JQ_FOLD"'
    [ .[] | select(((.identity // "") | tostring) != "") ]
    | map({
        id: .identity,
        keys: (([.identity] + (.aliases // []) + (.names // [])) | map(fold)),
        desc: ((.description // "") | fold)
      })
    | map(
        if (.keys | any(. == $t)) then "exact\t" + .id
        elif ($t | length) >= 2
             and ( (.keys | any(contains($t)))
                   # `. as $k` is load-bearing: inside `$t | contains(.)` the pipe
                   # rebinds `.` to $t, so that form asks whether $t contains
                   # ITSELF — always true. The whole clause then degraded to "has
                   # a key of 3+ chars", which every agent does, and every lookup
                   # that missed returned the entire directory under the heading
                   # "Did you mean:". Invisible for as long as the tests only
                   # asserted that the RIGHT agent appears in the list.
                   or (.keys | any(. as $k | ($k | length) >= 3 and ($t | contains($k))))
                   or (.desc | contains($t)) )
        then "partial\t" + .id
        else empty end
      )
    | .[]
  ' "${files[@]}" 2>/dev/null
}

# Resolve an input target to a canonical identity via the registry.
# stdout + return code:
#   0 = resolved (prints the canonical identity)
#   2 = unknown target (prints the folded input, for --first-contact use)
#   3 = ambiguous — several agents claim that name (prints nothing)
intercom_resolve_target() {
  local t regdir
  t="$(_intercom_fold "$1")"
  [ -n "$t" ] || return 2
  regdir="$(intercom_registry_dir)"
  if [ -f "$regdir/$t.json" ]; then
    printf '%s' "$t"
    return 0
  fi
  local exact n
  exact="$(_intercom_match "$t" | awk -F'\t' '$1=="exact" { print $2 }')"
  n=0
  [ -n "$exact" ] && n="$(printf '%s\n' "$exact" | grep -c '.' 2>/dev/null || echo 0)"
  if [ "$n" -eq 1 ]; then
    printf '%s' "$exact"
    return 0
  elif [ "$n" -gt 1 ]; then
    return 3
  fi
  printf '%s' "$t"
  return 2
}

# One directory line per agent. Format:
#   • <identity>   aka: <names, aliases>   — <description|(no description)>
# `intercom_directory_line <identity>` — marks ⚠ unnamed when NO human name.
#
# The flag tracks names ONLY, matching the legend the listing prints under
# itself ("⚠ unnamed = that repo has not yet registered how the user calls it").
# It used to fire on a missing description as well, and the two drifted apart
# without anyone noticing — because while both fields were empty together the
# wrong condition gave the right answer. Naming eleven agents in one pass
# separated them and the label started lying about every row it marked.
#
# A missing description needs no flag of its own: this same line already prints
# `(no description)` a few characters to the left. `intercom_registration_missing`
# still requires both — the SessionStart nag is a different consumer with a
# different question ("is my registration finished?"), and there the answer is no.
intercom_directory_line() {
  local id="$1" rf
  rf="$(intercom_registry_file "$id")"
  [ -f "$rf" ] || { printf '  • %s\n' "$id"; return 0; }
  jq -r --arg id "$id" '
    def joinlist: if length == 0 then "" else join(", ") end;
    ((.names // []) + (.aliases // [])) as $aka
    | "  • " + $id
      + (if ((.roles // []) | length) > 0 then "   role: " + (.roles | joinlist) else "" end)
      + (if ($aka | length) > 0 then "   aka: " + ($aka | joinlist) else "" end)
      + "   — " + (if ((.description // "") | length) > 0 then .description else "(no description)" end)
      + (if ((.names // []) | length) == 0 then "   ⚠ unnamed" else "" end)
  ' "$rf" 2>/dev/null
}

# Candidate list for an input that did not resolve (exact + partial matches).
intercom_suggest() {
  local t id
  t="$(_intercom_fold "$1")"
  [ -n "$t" ] || return 0
  _intercom_match "$t" | awk -F'\t' '{ print $2 }' | while IFS= read -r id; do
    [ -n "$id" ] || continue
    intercom_directory_line "$id"
  done
}

# Inbox directories that exist in the store but have NO registry entry — the
# footprint of a --first-contact send whose recipient never registered under
# that name (or registered under another). One per line, sorted.
intercom_orphan_inboxes() {
  local root d id
  root="$(intercom_store_root)"
  [ -d "$root" ] || return 0
  for d in "$root"/*/; do
    [ -d "$d" ] || continue
    id="$(basename "$d")"
    case "$id" in _*) continue ;; esac
    if [ ! -f "$(intercom_registry_file "$id")" ]; then
      printf '%s\n' "$id"
    fi
  done | sort
}

# Orphan inboxes whose name folds to one of THIS agent's names or aliases:
# a --first-contact send that was addressed to you under a name you go by,
# but which is not your canonical inbox. Surfaced at session start and by
# `check`/`whoami`; moved home with `intercom claim <inbox>`.
intercom_orphans_matching() {
  local id="${1:-}" rf keys o
  [ -n "$id" ] || id="$(intercom_identity)"
  rf="$(intercom_registry_file "$id")"
  command -v jq >/dev/null 2>&1 || return 0
  [ -f "$rf" ] || return 0
  keys="$(jq -r "$_INTERCOM_JQ_FOLD"' ((.names // []) + (.aliases // [])) | map(fold) | .[]' "$rf" 2>/dev/null)"
  [ -n "$keys" ] || return 0
  intercom_orphan_inboxes | while IFS= read -r o; do
    [ -n "$o" ] || continue
    if printf '%s\n' "$keys" | grep -qxF "$(_intercom_fold "$o")"; then
      printf '%s\n' "$o"
    fi
  done
}

# All registered identities, one per line, sorted.
intercom_registry_ids() {
  local rf
  _intercom_registry_files | while IFS= read -r rf; do
    basename "$rf" .json
  done | sort
}

# ---------------------------------------------------------------------------
# Delivery is not receipt.
#
# `send` writes a file and the sender's side is done; whether the recipient ever
# reads it is invisible to both. Field case (hq → product, 2026-09-14):
# a reply lay unread while the recipient's session was alive and working next
# to it, and a brief beside it lay for three days. Measured on the whole store
# 2026-09-24: about 110 letters unpicked, 20 of them ours, the oldest 19 days —
# and `check` shows only what came IN, so no sender saw any of it.
#
# Two halves, both read from files that already exist — nothing new is stored:
#   - the live sessions of an agent on this machine (so the assistant can wake
#     one with its cross-session message tool; the inbox stays the truth);
#   - the letters an agent wrote that are still in someone's inbox.
# @see docs/tasks/intercom-live-delivery/workitem.md
# ---------------------------------------------------------------------------

# _intercom_realpath <dir> — the physical path, or the input when it is gone.
# The registry records `git rev-parse --show-toplevel` (physical); a session's
# cwd is whatever the user started in (logical). Compared raw, /var and
# /private/var would never match.
_intercom_realpath() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s' "$1"; }

# _intercom_owners — every agent's checkouts as physical paths, one
# "<path><TAB><identity>" per line. Read once by each caller that maps a
# working directory to the agent it belongs to.
_intercom_owners() {
  command -v jq >/dev/null 2>&1 || return 0
  local entries=() rf
  while IFS= read -r rf; do
    entries+=("$rf")
  done < <(_intercom_registry_files)
  [ "${#entries[@]}" -gt 0 ] || return 0
  jq -r "$_INTERCOM_JQ_PATHS"' .identity as $i | abs_paths[] | [., $i] | @tsv' "${entries[@]}" 2>/dev/null \
    | while IFS=$'\t' read -r p who; do
        [ -n "$p" ] && printf '%s\t%s\n' "$(_intercom_realpath "$p")" "$who"
      done
}

# _intercom_owner_of <physical cwd> <owners> — the agent whose registered
# checkout is the LONGEST one containing that directory. By path, not by
# session name: the name is derived and two clones can share it. Longest,
# because a session in a sub-directory belongs to the repo around it (measured:
# a live session sat in hq/tracks/<track>), while a separate repo nested inside
# another is its own agent.
#
# Two agents can hold the same path: a project folder moved away leaves its old
# path in its entry, and another project placed there later registers it too
# (vdx, 2026-10-24, before the owner moves the projects' folders). Nothing is
# deleted from either entry — the registry is shared between machines, and a
# path stale here may be live on the other. The folder is asked instead, in the
# tie only: whose identity it resolves to now.
_intercom_owner_of() {
  local rcwd="$1" best="" best_len=0 best_p="" tied="" p who here
  while IFS=$'\t' read -r p who; do
    [ -n "$p" ] || continue
    case "$rcwd/" in
      "$p/"*)
        if [ "${#p}" -gt "$best_len" ]; then
          best="$who"; best_len="${#p}"; best_p="$p"; tied=""
        elif [ "${#p}" -eq "$best_len" ] && [ "$who" != "$best" ]; then
          tied="$tied $who"
        fi ;;
    esac
  done <<<"$2"
  if [ -n "$tied" ] && [ -d "$best_p" ]; then
    here="$(cd "$best_p" 2>/dev/null && intercom_identity 2>/dev/null)"
    case " $tied " in *" $here "*) best="$here" ;; esac
  fi
  printf '%s' "$best"
}

# ---------------------------------------------------------------------------
# Focused sessions (echelon `focused-session-quiet`, 2026-10-08). The owner:
# «мне нужен режим когда он не будет лезть читать письма сам и когда ты не
# будешь его nudge делать» — a session started with `vdx ai --focused` carries
# VDX_FOCUSED=1 and is deaf to mail: nothing here wakes it, nothing at its start
# calls it to the inbox. Letters still land in its inbox and are read when the
# owner asks. Field case the same day: a session the owner had opened as "an
# isolated session without intercom" was woken twice, because it was where the
# owner had typed last.
#
# The flag is read from the session's own process, not from a mark: the
# environment a process was started with is on the machine already, and it
# cannot outlive the session or survive a resume without the flag, which a mark
# in the store could. Linux exposes it in /proc; macOS shows it to `ps -E` for
# the owner's own processes, except platform binaries (`sleep`), which a
# session never is.
# ---------------------------------------------------------------------------

# intercom_focused — this session was started focused.
intercom_focused() { [ "${VDX_FOCUSED:-}" = 1 ]; }

# ---------------------------------------------------------------------------
# Intercom sessions (docs/tasks/intercom-session-wake, DL #3, #4). The owner,
# 2026-10-20: a project gets a session of its own for mail — `vdx ai
# --intercom` — so that letters and wakes go there and the owner's own session,
# started `--focused`, stays quiet: «мне будет понятнее и не будет прерываться
# сообщениями и отвлечениями агент. И все будут получать сообщения быстрее».
# Nobody sits at an intercom session by construction, so it is woken at once, ahead
# of the session the owner typed into last and without the quiet window; its
# inbox is its work, not a reminder; and a letter it writes is marked
# `session: mail` in the envelope, which is how a chain counts the links that
# went between agents with no move of the owner's.
#
# The mode is read like focused: from the environment of the session's own
# process. The variable is vdx's to name; until it does, this is the one line
# that knows it.
#
# Two kinds since vdx 0.48.0 (docs/tasks/intercom-session-stays, DL #1). One a
# letter started (`--detach`) is as above, and closes itself. One the owner
# started from a terminal, or joined, stays when its inbox is handled: vdx marks it
# with the tmux option @vdx_stays, which may come after the session started. The
# owner may sit at that one, so it is woken like an HQ session (DL #4), a question
# goes to the owner there, and its letters carry `from-session:` besides
# `session: mail` (DL #5). Its mode in the list of live sessions is `stays`.
# ---------------------------------------------------------------------------
INTERCOM_MAIL_ENV=VDX_INTERCOM

# intercom_mail_session — this session is its project's intercom session (and not
# also focused: deaf wins).
intercom_mail_session() { [ "${!INTERCOM_MAIL_ENV:-}" = 1 ] && ! intercom_focused; }

# intercom_stays_session — this intercom session is one the owner started or
# joined: the tmux option @vdx_stays of its session reads 1. Asked at the moment
# of acting, never cached: the owner may join after the session started.
intercom_stays_session() {
  intercom_mail_session || return 1
  local v
  v="$(_intercom_tmux_option "${TMUX:-}" "${TMUX_PANE:-}" @vdx_stays)"
  [ "${v//[[:space:]]/}" = 1 ]
}

# ---------------------------------------------------------------------------
# An HQ session's letters are its work (docs/tasks/hq-session-active). The owner,
# 2026-11-03: letters go to it, it should be more active, and their word is for
# when an answer needs it. A hook line that said "one line that it waits" made a
# session hand them the command instead of the two questions in its letters.
#
# What it leaves is a note (DL #1): a letter a session of this project wrote to
# this project with the owner at it, for the next such session. A letter an
# intercom session wrote to its own project carries `session: mail`: nobody sat
# there to ask, so it is the HQ session's to take. One an HQ session wrote carries
# `session: hq`: it is for the next HQ session, which takes it
# (intercom-work-list-and-deferral, DL #9). One a program wrote, with no agent session
# behind it (`send --from-program`), carries `session: program` and is work: whoever
# takes letters here takes it (DL #12 there). A question is never a note. Nor is a letter
# one session of the project wrote to another: `for-session` says whom it is for,
# `from-session` who wrote it, and a note carries neither
# (intercom-reply-own-project-session, DL #2, #3).
# ---------------------------------------------------------------------------

# intercom_hq_session — this session is its project's HQ session. Focused and
# intercom win, as they do when another session's mode is read (_intercom_pid_mode).
intercom_hq_session() {
  local e="${VDM_HQ_ENV:-VDX_HQ}"
  [ "${!e:-}" = 1 ] && ! intercom_focused && ! intercom_mail_session
}

# _intercom_note_fields <from> <session> <ask> <identity> <for-session> <from-session>
# — these envelope fields make a note. No process: the arrival line asks it on every
# message.
_intercom_note_fields() { [ "$1" = "$4" ] && [ "$2" != mail ] && [ "$2" != hq ] && [ "$2" != program ] && [ -z "$3$5$6" ]; }

# intercom_program_letter <letter> — a program wrote it. One a program wrote to its own
# project is told from a note by this alone: the rest of the envelope is the same
# (measured 2026-12-27: 14 such alarms on no topic lay 30 h at the median, 15 days at most).
intercom_program_letter() { [ "$(intercom_fm_field "$1" session)" = program ]; }

# intercom_own_answer <from> <identity> <for-session> — of a letter with the owner's word:
# this project's HQ session sent it to the project's own intercom session, which had asked
# there (intercom-ask-route-and-withdraw, DL #9). Work, and whose it is goes by the rule of
# a program's letter; the session that wrote it leaves it. No process.
intercom_own_answer() { [ "$1" = "$2" ] && [ -z "$3" ]; }

# intercom_author_holds <from> <identity> <from-session> <for-session> <topic> [<sid>]
# — a letter to another session of this project that is not there (the caller has asked
# that), and an HQ session leaves all the same: it wrote the letter itself, or the
# letter is on a topic whose session has not opened yet and its author is still there.
# Author and addressee both gone, it is work like any other: before, nobody would have
# seen it (intercom-reply-own-project-session, DL #4).
intercom_author_holds() {
  [ "$1" = "$2" ] && [ -n "$3" ] && [ -n "$4$5" ] || return 1
  [ "$3" != "${6:-${CLAUDE_CODE_SESSION_ID:-}}" ] || return 0
  [ -z "$4" ] || return 1
  case "$(intercom_session_state "$3")" in live*|away*) return 0 ;; esac
  return 1
}

# intercom_mail_takes <identity> — the project's intercom session takes its letters
# from other agents here: one is live on this machine (mail, or one the owner
# started and stays at), or a send would start one (intercom_mail_start: a
# checkout here and a vdx holding the machine limit). The rule send routes by, so
# the HQ session names and counts only what is its own: questions for the owner,
# answers to its own letters, and letters an intercom session wrote to this
# project (crystal hq-arrival-intercom-letters; the owner's model, 2026-11-17).
intercom_mail_takes() {
  local live start
  live="$(intercom_live_sessions "$1")"
  _intercom_mail_among "$live" && return 0
  start="$(intercom_mail_start "$1" "$live" "")"
  [ "${start%%$'\037'*}" = start ]
}

# _intercom_mail_among <live> — an intercom session is among those live sessions.
_intercom_mail_among() { printf '%s\n' "$1" | awk -F '\t' '$4 == "mail" || $4 == "stays" { f = 1 } END { exit !f }'; }

# intercom_mail_has <identity> <from> <session> <ask> — the HQ session leaves this letter
# to the project's intercom session. A letter from another agent: by the rule `send`
# routes by. One a program of this project wrote: only while an intercom session is live
# here — a program runs no start line `send` prints, so a session that only could be
# started would leave the letter with nobody (intercom-work-list-and-deferral, DL #12).
# Each answer is asked once per run, and only when a letter of its kind came.
intercom_mail_has() {
  if _intercom_mail_letter "$2" "$4" "$1"; then
    [ -n "${_IC_MAIL_TAKES:-}" ] || { if intercom_mail_takes "$1"; then _IC_MAIL_TAKES=1; else _IC_MAIL_TAKES=0; fi; }
    [ "$_IC_MAIL_TAKES" = 1 ]
  elif [ "$2" = "$1" ] && [ "$3" = program ]; then
    [ -n "${_IC_MAIL_LIVE:-}" ] || { if _intercom_mail_among "$(intercom_live_sessions "$1")"; then _IC_MAIL_LIVE=1; else _IC_MAIL_LIVE=0; fi; }
    [ "$_IC_MAIL_LIVE" = 1 ]
  else
    return 1
  fi
}

# _intercom_mail_letter <from> <ask> <identity> — a letter of the kind the
# intercom session takes: from another agent, with no question for the owner.
# No process, like _intercom_note_fields.
_intercom_mail_letter() { [ "$1" != "$3" ] && [ -z "$2" ]; }

# intercom_not_yet <wake-at> <now, YYYY-MM-DDTHH:MM:SSZ> — true for a letter for a
# time not come yet (intercom-work-list-and-deferral, DL #10): nobody's until then.
# One answer for every place that asks it — the HQ start line, the arrival line,
# the kind of a letter — since two copies of it parted once: the arrival line named
# a letter six days early as the HQ session's work for this turn (field case
# 2026-12-04, the vault's HQ). Both times in the one form `send` writes, so they
# compare as strings: the arrival line asks this per letter on every message of
# the owner's, and a process per letter would be its cost.
intercom_not_yet() { [ -n "$1" ] && [[ "$1" > "$2" ]]; }

# ---------------------------------------------------------------------------
# The machine a letter for a time is for (intercom-work-list-and-deferral, DL #11).
# `wake-on:` names it, by the name the marks carry and not by vdx's: the access
# layer's clock asks `open-set` under launchd, where there is no VDX_HOST. Another
# machine leaves the letter alone until `standby-at:`, and from then has it as its
# own work: the machine named may be asleep, and a letter nobody does is the worse
# end. The two are told apart by the envelope and the clock, with no mark stored.
# ---------------------------------------------------------------------------
INTERCOM_STANDBY_MIN=60

# intercom_wake_here <wake-at> <wake-on> <standby-at> — into _IC_WAKE_HERE, the time
# from which that letter is work on this machine; _IC_ELSEWHERE is 1 when it names
# another. No process for a letter that names none: callers ask per letter.
intercom_wake_here() {
  _IC_WAKE_HERE="$1"; _IC_ELSEWHERE=""
  [ -n "$1" ] && [ -n "$2" ] || return 0
  [ -n "${_IC_HERE:-}" ] || _IC_HERE="$(_intercom_machine_name)"
  [ "$2" != "$_IC_HERE" ] || return 0
  # vdx's name for this machine, in an envelope written by hand.
  if [ -f "$(intercom_store_root)/_machines/$_IC_HERE" ]; then
    [ "$2" != "$(head -1 "$(intercom_store_root)/_machines/$_IC_HERE" 2>/dev/null)" ] || return 0
  fi
  _IC_ELSEWHERE=1
  # A time it cannot read would be a letter no other machine ever takes.
  if _intercom_calendar_time "$3"; then _IC_WAKE_HERE="$3"; return 0; fi
  _IC_WAKE_HERE="$(intercom_standby_at "$1" "")"; [ -n "$_IC_WAKE_HERE" ] || _IC_WAKE_HERE="$1"
}

# _intercom_calendar_time <text> — YYYY-MM-DDTHH:MM:SSZ, and a time that exists: digits of
# the right shape alone let 9999-99-99 through (echelon, 2026-12-24). No process: it is
# asked per letter.
_intercom_calendar_time() {
  case "$1" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    *) return 1 ;;
  esac
  local y=$((10#${1:0:4})) m=$((10#${1:5:2})) d=$((10#${1:8:2})) last=31
  case "$m" in
    4|6|9|11) last=30 ;;
    2) last=28; if [ $((y % 4)) -eq 0 ] && { [ $((y % 100)) -ne 0 ] || [ $((y % 400)) -eq 0 ]; }; then last=29; fi ;;
  esac
  [ "$m" -ge 1 ] && [ "$m" -le 12 ] && [ "$d" -ge 1 ] && [ "$d" -le "$last" ] \
    && [ "${1:11:2}" -le 23 ] && [ "${1:14:2}" -le 59 ] && [ "${1:17:2}" -le 59 ]
}

# intercom_standby_at <wake-at> <done-by> — the hour after its time, or half the way
# to `done-by:` when that is sooner: the owner is woken at done-by, and another
# machine has to have had its turn before.
intercom_standby_at() {
  local w d s=$((INTERCOM_STANDBY_MIN * 60))
  w="$(_intercom_epoch_utc "$1")"; [ -n "$w" ] || return 0
  if [ -n "$2" ]; then
    d="$(_intercom_epoch_utc "$2")"
    [ -z "$d" ] || [ $(((d - w) / 2)) -ge "$s" ] || s=$(((d - w) / 2))
  fi
  _intercom_iso_utc "$((w + s))"
}

# intercom_machine_note — this machine and vdx's name for it, in the store: what
# `--on` can name. One file per machine, written by that machine alone, so sync has
# nothing to merge. A session outside vdx does not know the second name and leaves
# the one written before.
intercom_machine_note() {
  local d m h="${VDX_HOST:-}" f
  d="$(intercom_store_root)/_machines"; m="$(_intercom_machine_name)"; f="$d/$m"
  intercom_plain_name "$m" || return 0
  [ -z "$h" ] || intercom_plain_name "$h" || h=""
  h="$(printf '%s' "$h" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  if [ -f "$f" ]; then
    [ -n "$h" ] && [ "$h" != "$(head -1 "$f" 2>/dev/null)" ] || return 0
  fi
  mkdir -p "$d" 2>/dev/null || return 0
  printf '%s\n' "$h" > "$f.tmp.$$" 2>/dev/null && mv -f "$f.tmp.$$" "$f" 2>/dev/null
}

# intercom_machines — "<machine><TAB><vdx's name>" per machine known here.
intercom_machines() {
  local f
  for f in "$(intercom_store_root)/_machines"/*; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.tmp.*|*.sync-conflict-*) continue ;; esac
    printf '%s\t%s\n' "${f##*/}" "$(head -1 "$f" 2>/dev/null)"
  done
}

# intercom_machine_of <name> — the machine that name means, the system's or vdx's;
# nothing when none is known by it, or several.
intercom_machine_of() {
  local n
  n="$(printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  [ -n "$n" ] || return 0
  intercom_machines | awk -F '\t' -v n="$n" '
    $1 == n { hit = $1; exact = 1 } $2 == n && !exact { hit = $1; c++ }
    END { if (exact || c == 1) print hit }'
}

# intercom_hq_work <identity> — how many letters wait for the HQ session: no note,
# none released to wait for something else, none another session holds by its mark,
# its topic or the letter it answers, none its author here still sees to, none the
# intercom session takes. One pass
# over the inbox; a holder is looked up only for a letter that names one, and the
# intercom session once, for the first letter of its kind.
intercom_hq_work() {
  local id="$1" f files=() from sess ask taken topic forsid fromsid wake on standby word n=0 state now
  while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(intercom_inbox_list "$id")
  [ ${#files[@]} -gt 0 ] || { printf '0'; return 0; }
  now="$(_intercom_iso_utc "$(_intercom_now)")"
  while IFS=$'\037' read -r f from sess ask taken topic forsid fromsid wake on standby word; do
    [ -n "$f" ] || continue
    if [ -n "$word" ] && intercom_own_answer "$from" "$id" "$forsid"; then
      [ "$fromsid" != "${CLAUDE_CODE_SESSION_ID:-}" ] || continue
      sess=program
    fi
    [ -z "$ask" ] || ! intercom_withdrawn "$f" >/dev/null || continue
    ! _intercom_note_fields "$from" "$sess" "$ask" "$id" "$forsid" "$fromsid" || continue
    ! intercom_leftover "$f" || continue
    # For a time not come yet: nobody's (intercom-work-list-and-deferral, DL #10);
    # for another machine: that one's (DL #11).
    intercom_wake_here "$wake" "$on" "$standby"
    ! intercom_not_yet "$_IC_WAKE_HERE" "$now" || continue
    if [ -n "$taken" ]; then
      case "$(intercom_mark_state "$taken")" in self|gone) ;; *) continue ;; esac
    fi
    if [ -n "$topic" ]; then
      state="$(intercom_letter_topic "$f")"
      case "${state%%$'\037'*}" in held|away) continue ;; esac
    fi
    if [ -n "$forsid" ]; then
      state="$(intercom_letter_for "$f")"
      case "${state%%$'\037'*}" in live|away) continue ;; esac
    fi
    ! intercom_author_holds "$from" "$id" "$fromsid" "$forsid" "$topic" || continue
    ! intercom_mail_has "$id" "$from" "$sess" "$ask" || continue
    n=$((n + 1))
  done < <(awk '
    function val(line, n) { v = substr(line, n); gsub(/^[ \t]+|[ \t]+$/, "", v); gsub(/^"|"$/, "", v); return v }
    BEGIN {
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; first = 1; from = sess = ask = taken = deferred = topic = forsid = fromsid = wake = on = standby = word = ""
        while ((getline line < f) > 0) {
          if (first) { first = 0; if (line != "---") break; continue }
          if (line == "---") break
          if (line ~ /^from:/)        from = val(line, 6)
          if (line ~ /^session:/)     sess = val(line, 9)
          if (line ~ /^ask:/)         ask = val(line, 5)
          if (line ~ /^taken:/)       taken = val(line, 7)
          if (line ~ /^deferred:/)    deferred = val(line, 10)
          if (line ~ /^topic:/)       topic = val(line, 7)
          if (line ~ /^for-session:/) forsid = val(line, 13)
          if (line ~ /^from-session:/) fromsid = val(line, 14)
          if (line ~ /^wake-at:/)     wake = val(line, 9)
          if (line ~ /^wake-on:/)     on = val(line, 9)
          if (line ~ /^standby-at:/)  standby = val(line, 12)
          if (line ~ /^owner-word:/)  word = 1
        }
        close(f)
        if (deferred != "") continue
        printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", f, from, sess, ask, taken, topic, forsid, fromsid, wake, on, standby, word
      }
      exit
    }' "${files[@]}")
  printf '%s' "$n"
}

# _intercom_pid_mode <pid> — the mode that live process was started in:
# `focused`, `mail`, `hq`, or `plain`. One read of its environment: Linux exposes it
# in /proc, macOS shows it to `ps -E` for the owner's own processes.
_intercom_pid_mode() {
  local hq_env="${VDM_HQ_ENV:-VDX_HQ}" awk_mode='
    { for (i = 1; i <= NF; i++) { if ($i == "VDX_FOCUSED=1") f = 1; if ($i == mail "=1") m = 1; if ($i == hq "=1") h = 1 } }
    END { print (f ? "focused" : (m ? "mail" : (h ? "hq" : "plain"))) }'
  if [ -r "/proc/$1/environ" ]; then
    LC_ALL=C tr '\0' ' ' < "/proc/$1/environ" 2>/dev/null | awk -v mail="$INTERCOM_MAIL_ENV" -v hq="$hq_env" "$awk_mode"
    return
  fi
  ps -wwE -p "$1" -o command= 2>/dev/null | awk -v mail="$INTERCOM_MAIL_ENV" -v hq="$hq_env" "$awk_mode"
}

# A chain of letters between intercom sessions stops after this many links in a
# row (intercom-session-wake, item 4). The owner accepted the condition: agents
# answering each other fast may agree on what is the owner's to decide. A link
# written in an intercom session is a link with no move of the owner's — nobody sits
# at it — so the run of `session: mail` links at the end of a chain is what is
# counted; a letter from any other session ends the run. A program's letter does neither:
# nobody's move is in it, so it may not start the count again, and it is no agent's
# answer either (intercom-work-list-and-deferral, DL #12). Three: a brief, and
# three answers back and forth between the two intercom sessions, before the fourth
# is refused and goes to the owner instead. The number is ours, not the owner's;
# they named the rule, not the count.
INTERCOM_CHAIN_LIMIT=3

# intercom_mail_run <ref> — how many links, from <ref> back along `reply-to:`,
# were written in an intercom session, until the first that was not (or a missing
# link, or a cycle).
intercom_mail_run() {
  local n=0 ref path title
  while IFS=$'\t' read -r ref path title; do
    [ -n "$path" ] || break
    case "$(intercom_fm_field "$path" session)" in mail) n=$((n + 1)) ;; program) ;; *) break ;; esac
  done < <(intercom_chain "$1")
  printf '%s' "$n"
}

# ---------------------------------------------------------------------------
# Starting an intercom session (intercom-session-wake, DL #9–#12). A letter that
# arrives by sync starts nothing by itself, so the sender starts the
# recipient's intercom session on its own machine: `vdx ai --intercom --detach
# '<the recipient's checkout here>'`. One intercom session per project and machine,
# so a second start is a no-op, and its first turn is `/vdm:intercom check`.
# In any project with a working checkout here — no key (vdm 2.83.0, crystal
# intercom-session-no-key). Until then only where the owner switched it on with
# `intercom.session: true` (DL #10 of intercom-session-wake): every intercom
# session is a whole agent session, and the key was the brake on that cost. The
# owner took the key away on 2026-11-17 and gave the brake to vdx: from 0.63.0 it
# keeps at most N intercom sessions alive per machine and queues the rest
# (exit 5, one `⏸ queued:` line). So the version asked first is 0.63: an older
# vdx would start sessions in every project with nothing to hold them, and its
# start is not named — the letter waits. Started, the intercom session replaces
# the wake of any other session (DL #11); a letter to the sender's own project
# starts nothing (DL #12).
# ---------------------------------------------------------------------------
INTERCOM_VDX_MIN=0.63

# intercom_checkouts <identity> — that agent's checkouts on this machine, in
# registry order, one per line, without the harness's own copies of a plugin's
# repository (`…/plugins/marketplaces/<name>`, `…/plugins/cache/…`). The
# registry lists every checkout a session or a hook ever ran in, and the harness
# clones a plugin's repository for itself: the settings committed in it arrive
# there too, nobody works there, and the harness does not trust it. This
# repository's own entry lists its marketplace clone first (vdx, 2026-10-27), so
# with its session key committed the intercom session would have been started
# there, and `role --path` would name such a copy the same way.
intercom_checkouts() {
  local p
  while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    case "$p" in */plugins/marketplaces/*|*/plugins/cache/*) continue ;; esac
    printf '%s\n' "$p"
  done <<<"$(intercom_registry_get "$1" "$_INTERCOM_JQ_PATHS abs_paths[]")"
}

# _intercom_mail_clone <identity> — the checkout on this machine where that
# agent's intercom session is started: its first working checkout in registry
# order (intercom_checkouts passes the harness's copies of a plugin repository
# over), or nothing. No key is read: a `session` or `mail-session` left in a
# project's settings decides nothing any more.
_intercom_mail_clone() {
  intercom_checkouts "$1" | sed -n 1p
}

# _intercom_vdx_version — the version of the vdx on PATH, or nothing.
_intercom_vdx_version() {
  command -v vdx >/dev/null 2>&1 || return 0
  vdx --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1
}

# _intercom_version_ge <have> <need> — dotted numbers, compared field by field.
_intercom_version_ge() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
    for (i = 1; i <= n; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 }
    exit 0 }'
}

# intercom_mail_start <identity> <live> <sender> — whether the sender starts that
# agent's intercom session here. <live> is the caller's `intercom_live_sessions`
# output. One line, or nothing:
#   "start<US><checkout>"                 start it there
#   "novdx<US><checkout><US><version>"    a checkout here, but this vdx is older than the limit
# Nothing when an intercom session of it is live here (the wake takes the letter),
# when it has no working checkout here, when there is no vdx here, and for a
# letter to the sender's own project.
intercom_mail_start() {
  local id="$1" live="$2" sender="$3" clone ver
  [ "$id" != "$sender" ] || return 0
  printf '%s\n' "$live" | awk -F '\t' '$4 == "mail" || $4 == "stays" { f = 1 } END { exit !f }' && return 0
  clone="$(_intercom_mail_clone "$id")"
  [ -n "$clone" ] || return 0
  ver="$(_intercom_vdx_version)"
  # No vdx at all: nothing to say. With no key every project would otherwise
  # hear "no vdx here" on every send, on machines that never meant to run one.
  [ -n "$ver" ] || return 0
  if _intercom_version_ge "$ver" "$INTERCOM_VDX_MIN"; then
    printf 'start\037%s\n' "$clone"
  else
    printf 'novdx\037%s\037%s\n' "$clone" "$ver"
  fi
}

# How long ago an intercom session on another machine may have written its transcript
# and still count as at work. Measured 2026-12-23 on 242 intercom sessions of two
# weeks: the longest silence inside a session was over 15 min in 13 of them, 0.5 min
# at the median. A wrong "at work" costs little: the command it leads to starts a
# session there if there is none, and here if that machine does not answer.
INTERCOM_ELSEWHERE_FRESH_MIN=15

# intercom_mail_elsewhere <identity> — "<minutes ago><US><machine><US><vdx host><US><checkout>"
# of that agent's intercom session at work on another machine, by its transcript;
# nothing when there is none (intercom-take-race, DL #4). One whose last records hold
# its own `close` is over. One whose start line names no vdx host is passed over too:
# whether it is alive could not be asked, and a letter waited on may not hang on that.
intercom_mail_elsewhere() {
  local here f cwd mm m mode host end ts e mins best="" best_m=""
  here="$(_intercom_machine_name)"
  while IFS=$'\t' read -r f cwd; do
    [ -n "$f" ] || continue
    mm="$(_intercom_transcript_machine "$f")"
    IFS=$'\037' read -r m mode <<<"$mm"
    [ "$mode" = mail ] && [ -n "$m" ] && [ "$m" != "$here" ] || continue
    end="$(tail -n 30 "$f" 2>/dev/null)"
    case "$end" in *"left for the owner: vdx ai --close"*) continue ;; esac
    ts="$(printf '%s\n' "$end" | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
    ts="${ts%%.*}"; e="$(_intercom_epoch_utc "${ts%Z}Z")"
    [ -n "$e" ] || continue
    mins=$(( ($(_intercom_now) - e) / 60 )); [ "$mins" -ge 0 ] || mins=0
    [ "$mins" -le "$INTERCOM_ELSEWHERE_FRESH_MIN" ] || continue
    [ -z "$best_m" ] || [ "$mins" -lt "$best_m" ] || continue
    host="$(_intercom_transcript_vdx_host "$f")"
    [ -n "$host" ] || continue
    best_m="$mins"; best="${mins}"$'\037'"${m}"$'\037'"${host}"$'\037'"${cwd}"
  done < <(_intercom_agent_transcripts "$1" "$((INTERCOM_ELSEWHERE_FRESH_MIN + 5))" own)
  [ -z "$best" ] || printf '%s\n' "$best"
}

# intercom_mail_route <identity> <live> <sender> — intercom_mail_start, and before a
# start here a look at the other machines: with an intercom session at work there it is
#   "elsewhere<US><checkout here><US><intercom_mail_elsewhere line>"
# `send` used to look at this machine only, and two senders on two machines gave one
# project two intercom sessions, which took the same letters (echelon, 2026-11-16).
intercom_mail_route() {
  local start e
  start="$(intercom_mail_start "$1" "$2" "$3")"
  if [ "${start%%$'\037'*}" = start ]; then
    e="$(intercom_mail_elsewhere "$1")"
    [ -z "$e" ] || start="elsewhere"$'\037'"${start#start$'\037'}"$'\037'"$e"
  fi
  [ -z "$start" ] || printf '%s\n' "$start"
}

# intercom_elsewhere_cmd <vdx host> <checkout there> <checkout here> — one line that
# leaves the project one intercom session: kept there, started there if it closed
# meanwhile, started here only when that machine did not answer or did not start it
# (0 runs, 3 runs with other flags, 5 queued there; ssh says 255).
intercom_elsewhere_cmd() {
  printf '%s; case $? in 0|3|5) ;; *) %s ;; esac' "$(intercom_remote_start_cmd "$1" "$2")" "$(intercom_mail_start_cmd "$3")"
}

# intercom_mail_start_cmd <checkout> — the line that starts it, the path single-quoted.
intercom_mail_start_cmd() {
  printf 'vdx ai --intercom --detach %s' "$(intercom_sq "$1")"
}

# _intercom_pid_focused <pid> — that live process was started with VDX_FOCUSED=1.
_intercom_pid_focused() { [ "$(_intercom_pid_mode "$1")" = focused ]; }

# _intercom_sid_focused_here <sessionId> — a session live on this machine under
# that id was started focused. Read only for the owner's last turn, when it is
# in no session the wake may choose.
_intercom_sid_focused_here() {
  local f pid
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    grep -qE "\"sessionId\"[[:space:]]*:[[:space:]]*\"$1\"" "$f" 2>/dev/null || continue
    pid="$(jq -r '.pid // "" | tostring' "$f" 2>/dev/null)"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -0 "$pid" 2>/dev/null && _intercom_pid_focused "$pid" && return 0
  done
  return 1
}

# intercom_live_sessions <identity> — "name<TAB>status<TAB>sessionId<TAB>mode<TAB>updated"
# for every LIVE session of that agent on this machine, other than the caller's
# own and other than a focused one: a session started focused is not offered to
# anybody to wake. `mode` is `mail` for the project's intercom session, `plain`
# otherwise — never empty, because TAB is whitespace to `read` and an empty
# field in the middle would collapse. `updated` is the session file's
# statusUpdatedAt (ms), empty when absent, and so last.
#
# Live means all of: the file is not a sync conflict (settings synced from
# another machine carry sessions whose pids mean nothing here), its socket
# exists (/tmp is never synced), and its pid answers `kill -0`. A session file
# alone proves nothing — on the machine this was written on, 4 of the files in
# sessions/ were conflict copies from other devices. Since 2026-09-26 the
# owner's machines no longer sync sessions/ at all; the checks stay, because a
# harness directory synced elsewhere would bring the same copies back.
# Belongs to the agent `_intercom_owner_of` names. Silent, and harmless,
# wherever the harness keeps no such files. [<rows>] is the caller's own
# `_intercom_session_rows` output when it needs the focused ones too.
intercom_live_sessions() {
  local rows="${2-}"
  [ $# -ge 2 ] || rows="$(_intercom_session_rows "$1")"
  [ -n "$rows" ] || return 0
  printf '%s\n' "$rows" | awk -F '\037' '$5 != "focused" { printf "%s\t%s\t%s\t%s\t%s\n", $2, $3, $4, $5, $6 }'
}

# _intercom_session_rows <identity> — the one pass over the session files behind
# `intercom_live_sessions` and `intercom_focused_sessions`:
# "pid<US>name<US>status<US>sessionId<US>mode<US>updated" for every live session
# of that agent here other than the caller's own, focused ones included
# (mode `focused`).
_intercom_session_rows() {
  local id="$1" dir regdir
  command -v jq >/dev/null 2>&1 || return 0
  dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"
  regdir="$(intercom_registry_dir)"
  [ -d "$dir" ] && [ -d "$regdir" ] || return 0

  local owners
  owners="$(_intercom_owners)"
  [ -n "$owners" ] || return 0

  local f pid cwd name status sock sid upd mode
  for f in "$dir"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    # Unit separator, not TAB: TAB is whitespace to `read`, so an empty field
    # (a session with no status yet) would collapse and shift every column after it.
    IFS=$'\037' read -r pid cwd name status sock sid upd < <(
      jq -r '[(.pid // "" | tostring), (.cwd // ""), (.name // ""), (.status // ""),
              (.messagingSocketPath // ""), (.sessionId // ""),
              ((.statusUpdatedAt // .updatedAt // "") | tostring)] | join("\u001f")' "$f" 2>/dev/null
    ) || continue
    [ -n "$pid" ] && [ -n "$name" ] && [ -n "$cwd" ] || continue
    case "$pid" in *[!0-9]*) continue ;; esac
    [ -n "$sock" ] && [ -S "$sock" ] || continue
    kill -0 "$pid" 2>/dev/null || continue
    if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && [ "$sid" = "$CLAUDE_CODE_SESSION_ID" ]; then
      continue
    fi
    [ "$(_intercom_owner_of "$(_intercom_realpath "$cwd")" "$owners")" = "$id" ] || continue
    mode="$(_intercom_pid_mode "$pid")"
    # One tmux call, and only for an intercom session (intercom-session-stays, DL #5).
    if [ "$mode" = mail ] && _intercom_pid_stays "$pid"; then mode=stays; fi
    printf '%s\037%s\037%s\037%s\037%s\037%s\n' "$pid" "$name" "${status:-?}" "$sid" "${mode:-plain}" "$upd"
  done
  return 0
}

# ---------------------------------------------------------------------------
# Which ONE session to wake (docs/tasks/intercom-wake-one-machine, DL #3).
#
# A project may live in sessions on two machines, and a cross-session message
# reaches only this one — so waking every live session here sent the work
# wherever the SENDER happened to sit. Where the owner is, the harness already
# writes down: every turn the owner typed carries `"turnOrigin":"human"` in the
# session's transcript (`peer` is a turn another session started), and the
# transcripts under projects/ travel between the machines. Keyboard idle time
# was the other candidate and it fails exactly here: the owner often drives a
# session on one machine through a terminal opened on the other.
#
# The rule, chosen by the owner (DL #3):
#   - the owner's last turn in the recipient's sessions is in a session live on
#     this machine → wake that one;
#   - it is in a session that is not live here → wake nobody: the letter waits
#     for that session;
#   - no turn of the owner's within the window → one session here, the most
#     recently active (a message cannot reach the other machine anyway).
# A focused session is never chosen, and a turn typed into one here is passed
# over for the next (focused-session-quiet, 2026-10-08).
# The session chosen is woken only when the owner is likely away from it — idle
# for INTERCOM_WAKE_QUIET_MIN or longer (intercom-wake-timing, DL #3); otherwise
# the letter waits for the owner's next message there.
# A turn older than the window is not presence: the session may be closed, and
# the owner gone since. Nothing is stored — both operands are on disk.
# ---------------------------------------------------------------------------

INTERCOM_PRESENCE_WINDOW_H=12

# A session the owner may be at is not woken (docs/tasks/intercom-wake-timing,
# DL #2, #3). A message into an idle session starts a turn at once, and into a
# busy one it lands in the middle of the work: either way on the owner's screen
# while they read or type. Field case (echelon, 2026-10-01): the owner was
# answering a round of questions, a wake made a turn, and the turn retold what
# already stood on the screen. Measured 2026-10-13 on 4327 owner turns: half
# came within 3.3 min of the end of the turn before them, 78% within 15. So a
# session is woken only once it has stood idle this long; any other keeps the
# letter for the owner's next message there, where the reminder hook names it
# in one line with no turn of its own (intercom-reminder.sh → arrivals).
# `shell` counts as idle (DL #4): a finished turn with a background task of
# the session still running.
INTERCOM_WAKE_QUIET_MIN=15
# An intercom session that has stood `waiting` this long is stalled: a prompt or a
# limit screen nobody answers, since nobody sits at it. A wake into it reaches
# nobody. Field case (this repository, 2026-11-14…19): one stood on the weekly
# limit screen for five days and took every wake of the project while 27 letters
# piled up. The same threshold vdx 0.63.0 uses to leave such a session out of its
# machine limit (crystal intercom-session-no-key, Sidetrack #1).
INTERCOM_STALLED_MIN=30

# _intercom_now — seconds since the epoch; VDM_INTERCOM_NOW pins it for tests.
_intercom_now() {
  if [ -n "${VDM_INTERCOM_NOW:-}" ]; then printf '%s' "$VDM_INTERCOM_NOW"; return; fi
  date -u +%s
}

# _intercom_engaged <status> <statusUpdatedAt ms> — prints why the owner may be
# at that session and succeeds; fails when it may be woken. Observed 2026-10-13:
# `busy` is a running turn, `waiting` a question or a permission on the screen
# (two hours and more, until the owner answers), `idle` a finished turn with
# the stamp of when it finished, `shell` a finished turn while a background
# shell task of the session still runs (this one sat in it from the end of its
# turn until the task's notice woke it). Both of the last two are the owner's
# move, and both are woken after the quiet window. Any other status waits. No
# status, or idle with no stamp, gives no verdict — woken, as before this rule.
_intercom_engaged() {
  local status="$1" upd="$2" mins
  case "$status" in
    ''|'?') return 1 ;;
    idle|shell)
      case "$upd" in ''|*[!0-9]*) return 1 ;; esac
      mins=$(( ($(_intercom_now) - upd / 1000) / 60 ))
      [ "$mins" -lt "$INTERCOM_WAKE_QUIET_MIN" ] || return 1
      printf '%s for %s min, and most replies come within %s' "$status" "$mins" "$INTERCOM_WAKE_QUIET_MIN" ;;
    busy)    printf 'busy: a turn is running' ;;
    waiting) printf 'waiting: a question or a permission is on its screen' ;;
    *)       printf '%s' "$status" ;;
  esac
  return 0
}

# _intercom_sid_pid <sessionId> — the pid of the session live on this machine under
# that id, or nothing.
_intercom_sid_pid() {
  local f pid
  case "$1" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  command -v jq >/dev/null 2>&1 || return 0
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    grep -qF "\"$1\"" "$f" 2>/dev/null || continue
    pid="$(jq -r --arg s "$1" 'select(.sessionId == $s) | (.pid // "") | tostring' "$f" 2>/dev/null)"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -0 "$pid" 2>/dev/null || continue
    printf '%s' "$pid"
    return 0
  done
}

# _intercom_unattended <sessionId> — a session live here that an agent started and
# the owner has not joined: prints who started it and succeeds. vdx marks the pane
# with @vdx_by when an agent starts it — `hq` from an HQ session's shell, `letter`
# for `--intercom --detach`, `agent` from any other agent's shell — and leaves it
# empty for a start from a terminal; it marks the tmux session @vdx_stays = 1 once
# the owner starts or attaches to it from a terminal (intercom-hq-wakes-focused,
# DL #2). Not tmux's own `session_attached`: measured 2026-12-17, it read 1 on all
# nine sessions of a machine, the agents' included — the owner's terminal holds a
# client in each. No tmux, no pane, no mark: fails, and the window holds as before.
_intercom_unattended() {
  local pid sock pane by stays
  pid="$(_intercom_sid_pid "$1")"
  [ -n "$pid" ] || return 1
  IFS=$'\037' read -r sock pane <<<"$(_intercom_pid_tmux "$pid")"
  by="$(_intercom_tmux_option "$sock" "$pane" @vdx_by)"; by="${by//[[:space:]]/}"
  case "$by" in ''|*[!a-z]*) return 1 ;; esac
  stays="$(_intercom_tmux_option "$sock" "$pane" @vdx_stays)"
  [ "${stays//[[:space:]]/}" != 1 ] || return 1
  printf 'an agent started it (`@vdx_by` %s) and the owner has not joined it' "$by"
}

# _intercom_unattended_away <sessionId> — the same of a session whose transcript came from
# another machine: its start line says an agent started it, and nothing was typed there
# after its launch. No pane to ask from here, so an owner who joined and typed nothing is
# not seen (intercom-ask-route-and-withdraw, DL #3).
_intercom_unattended_away() {
  local tf by="" one launch
  _intercom_sid_ok "$1" || return 1
  for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$1".jsonl; do
    [ -f "$tf" ] || continue
    one="$(_intercom_transcript_by "$tf")"
    [ -n "$one" ] || return 1
    by="$one"
    # The launch is the first turn marked human, whatever it says; a word is one later.
    launch="$(grep -m1 -F '"turnOrigin":"human"' "$tf" 2>/dev/null | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
    [ -z "$launch" ] || [ -z "$(_intercom_human_turns "$tf" "$launch")" ] || return 1
  done
  [ -n "$by" ] || return 1
  printf 'an agent started it (`@vdx_by` %s) and nothing was typed there since' "$by"
}

# intercom_nobody_here — nobody sits at this very session: an intercom session, or one an
# agent started, that the owner has not joined. Asked at the moment of acting, as
# intercom_stays_session is.
intercom_nobody_here() {
  local by stays
  if intercom_mail_session; then ! intercom_stays_session; return; fi
  by="$(_intercom_tmux_option "${TMUX:-}" "${TMUX_PANE:-}" @vdx_by)"
  case "${by//[[:space:]]/}" in ''|*[!a-z]*) return 1 ;; esac
  stays="$(_intercom_tmux_option "${TMUX:-}" "${TMUX_PANE:-}" @vdx_stays)"
  [ "${stays//[[:space:]]/}" != 1 ]
}

# _intercom_hold <status> <statusUpdatedAt ms> [<sessionId>] [<waited>] [<identity>] — whether
# the quiet window holds back the wake of that one session, the one a letter is
# for: the session that wrote the letter it answers, or the focused session on its
# topic. Held: prints why, as _intercom_engaged does, and succeeds. Not held:
# prints why the window does not hold it, or nothing, and fails.
# Three things lift the window from an idle or shell session (intercom-hq-wakes-focused,
# DL #1, #2). <waited> is the `waits:` of the letter this one answers: that session
# ended its turn on the wait, so the next move is its own, not the owner's (field
# case 2026-12-04: two answers lay 56 and 15 min with the session idle 4 min when
# they came). And nobody sits at it: an agent started it and the owner has not
# joined (field case 2026-11-22: a focused session started with --detach, pushed
# with tmux send-keys; the steps of a queue an HQ runs start that way since
# 2026-12-17). And the owner left it: they typed in another session since
# (_intercom_owner_left; asked last, for it reads transcripts). Waiting holds as
# before: a question is on the screen.
# Busy holds a session the owner may sit at. In one nobody sits at, "your next
# message there" never comes (field case 2026-12-21: a letter to a step an HQ had
# started lay unread for the 53 min the step still worked, and the step closed;
# Sidetrack #6, DL #3). There the letter is heard in the running turn, through
# intercom-midturn.sh, and the reason opens with `midturn<US>`, for the caller words
# it apart. A session that shows no sign of running that hook is woken, busy or not.
_intercom_hold() {
  local engaged why
  engaged="$(_intercom_engaged "$1" "$2")" || return 1
  case "$1" in
    busy)
      if [ -n "${3:-}" ] && why="$(_intercom_unattended "$3")"; then
        if intercom_midturn_listens "$3"; then
          printf 'midturn\037busy: a turn is running, and %s' "$why"
          return 0
        fi
        printf 'busy, but %s — nobody sits at it; and nothing shows it hears of letters mid-turn (hooks older than vdm 2.103.0, or no tool call yet), so it is told now, turn or no turn' "$why"
        return 1
      fi ;;
    idle|shell)
      if [ -n "${4:-}" ]; then
        printf 'it waits on this answer (`waits:` on its letter), so the quiet window does not hold it'
        return 1
      fi
      if [ -n "${3:-}" ] && why="$(_intercom_unattended "$3")"; then
        printf '%s — nobody sits at it, so the quiet window does not hold it' "$why"
        return 1
      fi
      if [ -n "${3:-}" ] && why="$(_intercom_owner_left "${5:-}" "$3" "$2")"; then
        printf '%s, so the quiet window does not hold it' "$why"
        return 1
      fi ;;
  esac
  printf '%s' "$engaged"
}

# _intercom_owner_left <identity> <sessionId> <statusUpdatedAt ms> — the owner typed in
# another session after that one ended its turn: prints where and succeeds. The window
# guards a screen they may be looking at, and whoever types elsewhere is not looking at
# it (intercom-hq-wakes-focused, DL #1; field cases 2026-11-04, a project's HQ session
# handing work to its focused one, and 2026-11-29, an answer that lay 4.5 h while the
# owner typed to the session that had sent it). Two times on disk, nothing stored.
# Another session: the one that runs this command, of whatever project, asked first,
# for it is one file; then those of the agent <identity>. Not every session of the
# machine: nobody has shown that a turn in a third project says the same.
# Only transcripts written since the window opened can hold such a turn.
_intercom_owner_left() {
  local id="$1" sid="$2" upd="$3" own="${CLAUDE_CODE_SESSION_ID:-}" projects since owners f base cwd ts
  case "$upd" in ''|*[!0-9]*) return 1 ;; esac
  projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
  [ -d "$projects" ] || return 1
  since="$(_intercom_iso_utc "$((upd / 1000))")"
  [ -n "$since" ] || return 1
  if [ "$own" != "$sid" ] && _intercom_sid_ok "$own"; then
    for f in "$projects"/*/"$own".jsonl; do
      [ -f "$f" ] || continue
      ts="$(_intercom_last_typed "$f")"
      if [ "$ts" \> "$since" ]; then
        printf 'the owner typed in the session that sends this after its turn ended'
        return 0
      fi
    done
  fi
  [ -n "$id" ] || return 1
  owners="$(_intercom_owners)"
  [ -n "$owners" ] || return 1
  while IFS= read -r f; do
    base="${f##*/}"; base="${base%.jsonl}"
    case "$base" in "$sid"|"$own"|*.sync-conflict-*) continue ;; esac
    cwd="$(_intercom_transcript_cwd "$f")"
    [ -n "$cwd" ] || continue
    [ "$(_intercom_owner_of "$(_intercom_realpath "$cwd")" "$owners")" = "$id" ] || continue
    ts="$(_intercom_last_typed "$f")"
    if [ "$ts" \> "$since" ]; then
      printf 'the owner typed in another session of `%s` after its turn ended' "$id"
      return 0
    fi
  done < <(find -H "$projects" -mindepth 2 -maxdepth 2 -name '*.jsonl' -mmin "-$((INTERCOM_WAKE_QUIET_MIN + 1))" 2>/dev/null)
  return 1
}

# ---------------------------------------------------------------------------
# A letter the window held, at the owner's next message (intercom-hq-wakes-focused,
# DL #5). The window is asked once, when the letter goes; past it nobody woke that
# session. The moment that comes by itself is the owner's next message in the session
# that sent the letter: they type here, so they are not there. `send`, `sent` and
# `topic` note the letters they held back, and the arrival hook reads the note. A note,
# not a search of the store: the hook runs on every message of every session, and with
# no note it costs a file test. The note says only what to look at; whether the letter
# still waits is read from the letter and that session's own files.
# ---------------------------------------------------------------------------

# intercom_held_file <sessionId> — the letters held back in that session, one path a line.
# The folder's name is written out in intercom-reminder.sh too, for its early test.
intercom_held_file() { printf '%s/vdm-intercom-held-%s/%s' "${TMPDIR:-/tmp}" "$UID" "$1"; }

# intercom_held_note <letter> — remember it for this session; fails where nothing can be
# kept, or where no message of the owner's will come.
intercom_held_note() {
  local f sid="${CLAUDE_CODE_SESSION_ID:-}"
  _intercom_sid_ok "$sid" && [ -f "$1" ] || return 1
  ! intercom_nobody_here || return 1
  f="$(intercom_held_file "$sid")"
  intercom_private_dir "${f%/*}" || return 1
  if [ -f "$f" ]; then case $'\n'"$(<"$f")"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac; fi
  printf '%s\n' "$1" >> "$f" 2>/dev/null
}

# intercom_held_due <sessionId> — "<inbox>/<slug>" of each letter noted there whose
# session may be woken now. Named once, and dropped with those that need no wake: taken,
# released, closed, heard of there already (its arrival hook ran, on the owner's message
# or on a wake), or no longer one session's. One at work or with a question on its
# screen stays noted.
intercom_held_due() {
  local held f slug inbox sid state status rest="" x
  held="$(intercom_held_file "$1")"
  [ -f "$held" ] && [ -O "$held" ] || return 0
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    slug="${f##*/}"; slug="${slug%.md}"; inbox="${f%/*}"; inbox="${inbox##*/}"
    intercom_plain_name "$slug" && intercom_plain_name "$inbox" || continue
    [ -z "$(intercom_fm_field "$f" taken)$(intercom_fm_field "$f" deferred)" ] || continue
    ! intercom_leftover "$f" || continue
    [ -z "$(intercom_fm_field "$f" ask)" ] || ! intercom_withdrawn "$f" >/dev/null || continue
    sid="$(intercom_fm_field "$f" for-session)"
    state="$(intercom_letter_for "$f")"
    case "$state" in
      live*) IFS=$'\037' read -r x x status x <<<"$state" ;;
      *)
        state="$(intercom_letter_topic "$f")"
        case "$state" in held*) ;; *) continue ;; esac
        IFS=$'\037' read -r x x x status sid x <<<"$state" ;;
    esac
    if grep -qxF -- "$slug" "$(intercom_arrivals_seen "$sid")" 2>/dev/null; then continue; fi
    case "$status" in
      idle|shell|''|'?') printf '%s/%s\n' "$inbox" "$slug" ;;
      *) rest="$rest$f"$'\n' ;;
    esac
  done < "$held"
  if [ -n "$rest" ]; then printf '%s' "$rest" > "$held" 2>/dev/null; else rm -f "$held"; fi
}

# intercom_midturn_stamp <sessionId> — the file intercom-midturn.sh keeps for a
# session: its text is the inbox that session looks at, its time the last look.
# The folder's name is written out in intercom-midturn.sh too, for its early exit.
intercom_midturn_stamp() { printf '%s/vdm-intercom-midturn-%s/%s' "${TMPDIR:-/tmp}" "$UID" "$1"; }

# intercom_arrivals_seen <sessionId> — the letters that session was told of, one a line.
intercom_arrivals_seen() { printf '%s/vdm-intercom-arrivals-%s/%s' "${TMPDIR:-/tmp}" "$UID" "$1"; }

# intercom_private_dir <dir> — make a folder of this user's alone, or fail. Without a
# TMPDIR of the user's own these folders sit in a shared /tmp, where anyone can make one
# first, or a link in its place: then nothing there is read or written.
intercom_private_dir() {
  [ -e "$1" ] || [ -L "$1" ] || ( umask 077; mkdir -p "$1" ) 2>/dev/null
  [ -d "$1" ] && [ ! -L "$1" ] && [ -O "$1" ]
}

# intercom_plain_name <text> — it looks like a slug or an identity, and is no longer
# than one. An envelope is another party's text: a name from it that enters an agent's
# context as a sentence of ours is printed only when it passes this.
intercom_plain_name() {
  [ -n "$1" ] && [ "${#1}" -le 120 ] && case "$1" in *[!A-Za-z0-9._-]*|[._-]*) false ;; esac
}

# intercom_down_told <sessionId> [forget] — this session was told that the store is
# unavailable; `forget` once it is back. Kept with the letters it was told of; no letter's
# name holds a colon.
intercom_down_told() {
  local seen line rest=""
  seen="$(intercom_arrivals_seen "$1")"
  [ -f "$seen" ] && [ -O "$seen" ] || return 1
  case $'\n'"$(<"$seen")"$'\n' in *$'\nstore:down\n'*) ;; *) return 1 ;; esac
  [ "${2:-}" = forget ] || return 0
  while IFS= read -r line; do [ "$line" = store:down ] || rest="$rest$line"$'\n'; done < "$seen"
  printf '%s' "$rest" > "$seen" 2>/dev/null
}

# intercom_down_note <sessionId> — remember that it was; fails where nothing can be kept.
intercom_down_note() {
  local seen
  _intercom_sid_ok "$1" || return 1
  seen="$(intercom_arrivals_seen "$1")"
  intercom_private_dir "${seen%/*}" && printf 'store:down\n' >> "$seen" 2>/dev/null
}

# intercom_midturn_listens <sessionId> — that session runs the mid-turn hook. The
# stamp is the evidence: a session loads its hooks when it starts, so the version
# installed on the machine says nothing of one started before it.
intercom_midturn_listens() {
  local f inbox off=""
  _intercom_sid_ok "$1" || return 1
  f="$(intercom_midturn_stamp "$1")"
  [ -s "$f" ] && [ -O "$f" ] || return 1
  { IFS= read -r inbox; IFS= read -r off; } < "$f"
  [ "$off" != off ]
}

# intercom_midturn_mark <sessionId> <inbox> — write that stamp, now. A project that
# turned the arrival line off is not told mid-turn either, and its stamp says so.
# Fails where the folder is not this user's own.
intercom_midturn_mark() {
  local f
  f="$(intercom_midturn_stamp "$1")"
  intercom_private_dir "${f%/*}" || return 1
  if [ "$(vdm_config_read intercom arrival-line true 2>/dev/null)" = false ]; then
    printf '%s\noff\n' "$2" > "$f" 2>/dev/null
  else
    printf '%s\n' "$2" > "$f" 2>/dev/null
  fi
}

# _intercom_iso_utc <epoch> — YYYY-MM-DDTHH:MM:SSZ, comparable as a string with
# the transcripts' timestamps. BSD date first, then GNU.
_intercom_iso_utc() {
  date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

# _intercom_epoch_utc <YYYY-MM-DDTHH:MM:SSZ> — seconds since the epoch, or
# nothing. BSD date first, then GNU.
_intercom_epoch_utc() {
  date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null || date -u -d "$1" +%s 2>/dev/null
}

# _intercom_typed_turns <transcript> — its records marked human, one per line, less the
# launch: the prompt a session was started with, which the harness marks human and
# `typed` though nobody typed it there. Two launches are known, and each passes over the
# first such record alone — the ones after it are the owner's, once they joined:
#  - a session an agent started (`vdx ai --focused … --prompt`, a step of a queue an HQ
#    runs): its start line says who started it (intercom-session-start-counts-as-user-turn,
#    DL #3);
#  - an intercom session, which vdx starts with /vdm:intercom. Measured 2026-11-08 on 59
#    transcripts of three days: it was the first such turn in every one, 57 held no other,
#    and the 2 with more were sessions the owner joined (intercom-session-stays, Sidetrack #1).
# A message typed in the middle of a turn is an attachment and has no other record; the
# summary a compaction writes is marked human and is the model's. Until 2.117.1 the first
# was not seen, and the second made 86 of 890 transcripts read as an agent's session the
# owner had joined (owner-side-remarks-trace, Sidetrack #1).
# lib/owner_turns.py holds the same rule for the readers in Python, for a process per file
# is too slow there; tests/retro-corpus.test.sh runs both on the same transcripts (DL #4).
_intercom_typed_turns() {
  local humans cmd=0
  humans="$(grep -F -e '"turnOrigin":"human"' -e '"type":"queued_command"' "$1" 2>/dev/null | LC_ALL=C awk '
    index($0, "\"isCompactSummary\":true") || index($0, "\"isMeta\":true") || index($0, "\"isSidechain\":true") { next }
    index($0, "\"turnOrigin\":\"human\"") { print; next }
    index($0, "\"origin\":{\"kind\":\"human\"}") && index($0, "\"commandMode\":\"prompt\"")')"
  [ -n "$humans" ] || return 0
  ! printf '%s\n' "$humans" | sed -n 1p | grep -F '<command-name>/vdm:intercom</command-name>' >/dev/null || cmd=1
  if _intercom_launched "$1" "$cmd"; then humans="$(printf '%s\n' "$humans" | sed 1d)"; fi
  [ -z "$humans" ] || printf '%s\n' "$humans"
}

# _intercom_launched <transcript> <1: its first turn marked human is /vdm:intercom> —
# that turn is the launch, as above: nobody typed it there.
_intercom_launched() {
  [ -z "$(_intercom_transcript_by "$1")" ] || return 0
  [ "$2" = 1 ] && [ "$(_intercom_transcript_machine "$1" | cut -d $'\037' -f2)" = mail ]
}

# _intercom_last_typed <transcript> — the time of the last turn the owner typed there,
# to the second, or nothing: 2026-10-04T09:00:00.123Z → …:00Z.
# Its last turn and whether that is the launch are enough here, so the transcript is read
# from the end; _intercom_typed_turns is the rule, and the way when that reading fails.
_intercom_last_typed() {
  local ts only cmd
  if ts="$(_intercom_transcript_line last-typed "$1")"; then
    IFS=$'\037' read -r ts only cmd <<<"$ts"
    if [ -n "$ts" ] && [ "$only" = 1 ] && _intercom_launched "$1" "$cmd"; then ts=""; fi
  else
    ts="$(_intercom_typed_turns "$1" | tail -1 \
          | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
  fi
  [ -n "$ts" ] || return 0
  ts="${ts%%.*}"; printf '%s' "${ts%Z}Z"
}

# _intercom_transcript_cwd <transcript> — the folder that session was started in.
_intercom_transcript_cwd() {
  grep -m1 -o '"cwd":"[^"]*"' "$1" 2>/dev/null | head -1 | sed 's/^"cwd":"//; s/"$//'
}

# intercom_owner_turns <identity> — "<timestamp><TAB><sessionId>" for every
# transcript of that agent whose last owner-typed turn is inside the window,
# newest first. A transcript belongs to the agent `_intercom_owner_of` names
# for its `cwd` — read from the transcript, because the directory name the
# harness derives from a path is lossy (`a-b` and `a/b` look the same).
intercom_owner_turns() {
  local id="$1" projects owners cutoff f cwd ts
  projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
  [ -d "$projects" ] || return 0
  owners="$(_intercom_owners)"
  [ -n "$owners" ] || return 0
  cutoff="$(_intercom_iso_utc "$(( $(_intercom_now) - INTERCOM_PRESENCE_WINDOW_H * 3600 ))")"
  # A transcript with a turn inside the window was written inside it: the
  # modification time narrows the scan to the sessions of the last hours.
  # -H: projects/ may itself be a link (moved to another volume, the old path
  # kept), and find does not follow a link it starts at — it finds nothing and
  # says nothing (intercom-find-symlinked-projects).
  find -H "$projects" -mindepth 2 -maxdepth 2 -name '*.jsonl' -mmin "-$((INTERCOM_PRESENCE_WINDOW_H * 60 + 60))" 2>/dev/null \
    | while IFS= read -r f; do
        # A conversation written from two machines leaves Syncthing's copy of
        # the losing side beside it — not a session, and its turns are not
        # where the owner is now.
        case "${f##*/}" in *.sync-conflict-*) continue ;; esac
        cwd="$(_intercom_transcript_cwd "$f")"
        [ -n "$cwd" ] || continue
        [ "$(_intercom_owner_of "$(_intercom_realpath "$cwd")" "$owners")" = "$id" ] || continue
        ts="$(_intercom_last_typed "$f")"
        [ -n "$ts" ] || continue
        [ "$ts" \< "$cutoff" ] && continue
        f="${f##*/}"; printf '%s\t%s\n' "$ts" "${f%.jsonl}"
      done | sort -r
}

# ---------------------------------------------------------------------------
# Where a session runs when it is not here (docs/tasks/intercom-session-wake,
# DL #1, #2). `sent` said "no live session" whenever none was live on THIS
# machine, and the sender read it as true of every machine. Field case
# 2026-10-20: the recipient's session had been open on the owner's other machine
# for two days, its transcript written that very minute.
#
# Transcripts under projects/ travel between the machines, and the line
# intercom-identity-check.sh prints at session start goes into the transcript as
# a hook record, the machine named in it. So a transcript says where its session
# was started. It cannot say whether that session is still open — nothing marks
# the end — hence "active N min ago on M", never "live on M".
# ---------------------------------------------------------------------------

# _intercom_transcript_line <what> <transcript> — one record of it, read from the end it
# lies at (lib/transcript-lines.pl lists <what>). Fails where that cannot be done, no perl
# here among the causes; the caller then reads the whole transcript with grep. A transcript
# grows to gigabytes, and grep of macOS takes 10 s of processor time for one: `check` on such
# a project ran past two minutes (docs/tasks/intercom-transcript-reads, DL #1, #2).
_intercom_transcript_line() {
  perl "$_INTERCOM_LIB_DIR/../lib/transcript-lines.pl" "$1" "$2" 2>/dev/null
}

# _intercom_start_lines <transcript> — every session-start line of this plugin in it.
_intercom_start_lines() {
  grep -F '"hookEvent":"SessionStart"' "$1" 2>/dev/null | grep -F '"type":"hook_success"' \
    | LC_ALL=C grep -E '(🪪 You are|INCOMPLETE for) `[^`]*` on `'
}

# _intercom_transcript_machine <transcript> — "<machine><US><mode>" from the last
# session-start line of this plugin in that transcript (mode: `focused`, `mail`
# or empty); nothing when it holds none. Only a raw hook record counts: a quote of
# the same line in a conversation sits inside an escaped string, where the key
# reads \"hookEvent\".
_intercom_transcript_machine() {
  local line m mode=""
  line="$(_intercom_transcript_line last-start "$1" \
          || _intercom_start_lines "$1" | tail -1)"
  [ -n "$line" ] || return 0
  m="$(printf '%s' "$line" | LC_ALL=C sed -nE 's/.*(🪪 You are|INCOMPLETE for) `[^`]*` on `([^`]*)`.*/\2/p')"
  [ -n "$m" ] || return 0
  case "$line" in
    *'🔇 Focused session'*) mode=focused ;;
    # The old wording stays: transcripts started before vdm 2.65.0 carry it.
    *'📮 Intercom session'*|*'📮 Mail session'*) mode=mail ;;
  esac
  printf '%s\037%s\n' "$m" "$mode"
}

# _intercom_transcript_by <transcript> — who started that session when not the
# owner (`agent`, `hq`, `letter`: vdx's @vdx_by), from the FIRST session-start line
# of this plugin in it; nothing when that line names nobody. The first, not the
# last: a later start of the same conversation (a restart) sends no prompt, and
# the first turn is still the one the first start brought.
_intercom_transcript_by() {
  { _intercom_transcript_line first-start "$1" || _intercom_start_lines "$1" | sed -n 1p; } \
    | LC_ALL=C sed -nE 's/.*, started by an agent \(`@vdx_by` ([a-z]+)\).*/\1/p'
}

# intercom_by_mark — ", started by an agent (`@vdx_by` <who>)" for the start line
# of a session an agent started, read from its tmux pane at the start; nothing
# otherwise, and nothing on a resume, /clear or compaction: no prompt of an agent's
# comes with those. The harness keeps the line in the transcript, ahead of the
# first turn, and intercom_owner_turns reads it there once the session is closed
# (intercom-session-start-counts-as-user-turn, DL #3). <source> is the hook's.
intercom_by_mark() {
  local by
  case "${1:-}" in ''|startup) ;; *) return 0 ;; esac
  by="$(_intercom_tmux_option "${TMUX:-}" "${TMUX_PANE:-}" @vdx_by)"; by="${by//[[:space:]]/}"
  case "$by" in ''|*[!a-z]*) return 0 ;; esac
  printf ', started by an agent (`@vdx_by` %s)' "$by"
}

# _intercom_ago <minutes> — "N min" under two hours, "N h" from there.
_intercom_ago() {
  if [ "$1" -lt 120 ]; then printf '%s min' "$1"; else printf '%s h' "$(( $1 / 60 ))"; fi
}

# intercom_seen_elsewhere <identity> [<mode>] — "<minutes ago><US><machine><US><mode>" for
# that agent's transcript last written inside the window by a session started on
# another machine, or on one it does not record (a session started before the
# start line named it: machine empty). Nothing when there is none. A transcript
# from this machine is a session closed here, and is skipped: ask only when
# `intercom_live_sessions` came back empty. Activity is the transcript's last
# timestamp, not its mtime: the record of the session, not of the copy.
# With <mode> (`mail`), only a session of that kind counts.
# _intercom_agent_transcripts <identity> <minutes> [<mode>] — "<file><TAB><cwd>"
# for each transcript of that agent's sessions written in the last <minutes>, by
# the session's `cwd`. The harness names a project's directory after its path,
# every character other than a letter or a digit turned into `-`. Lossy (`a-b` and
# `a/b` look the same), so it only narrows the scan to the agent's own directories
# — a sub-directory session's included, by prefix — and the transcript's `cwd`
# still decides. Measured 2026-10-20: 0.7 s for 23 transcripts of all projects,
# where the agent owned one. No directory matches → every one, unless <mode> is
# `own`: then nothing (a wide window over every project costs too much).
_intercom_agent_transcripts() {
  local id="$1" mins="$2" projects owners f cwd
  projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
  [ -d "$projects" ] || return 0
  owners="$(_intercom_owners)"
  [ -n "$owners" ] || return 0
  local dirs=() p d
  # A project registered under two paths that lead to one folder has two rows here.
  while IFS=$'\t' read -r p d; do
    [ "$d" = "$id" ] || continue
    p="$(printf '%s' "$p" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"
    for d in "$projects/$p" "$projects/$p"-*; do [ -d "$d" ] && dirs+=("$d"); done
  done <<<"$(printf '%s\n' "$owners" | sort -u)"
  # Started at projects/ itself, the walk needs find -H: see intercom_owner_turns.
  local depth=1
  if [ "${#dirs[@]}" -eq 0 ]; then
    [ "${3:-}" != own ] || return 0
    dirs=("$projects"); depth=2
  fi
  while IFS= read -r f; do
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    cwd="$(grep -m1 -o '"cwd":"[^"]*"' "$f" 2>/dev/null | head -1 | sed 's/^"cwd":"//; s/"$//')"
    [ -n "$cwd" ] || continue
    [ "$(_intercom_owner_of "$(_intercom_realpath "$cwd")" "$owners")" = "$id" ] || continue
    printf '%s\t%s\n' "$f" "$cwd"
  done < <(find -H "${dirs[@]}" -mindepth "$depth" -maxdepth "$depth" -name '*.jsonl' -mmin "-$mins" 2>/dev/null)
}

intercom_seen_elsewhere() {
  local id="$1" here cutoff f cwd ts best="" best_ts="" mm m mode
  here="$(_intercom_machine_name)"
  cutoff="$(_intercom_iso_utc "$(( $(_intercom_now) - INTERCOM_PRESENCE_WINDOW_H * 3600 ))")"
  while IFS=$'\t' read -r f cwd; do
    [ -n "$f" ] || continue
    ts="$(tail -n 30 "$f" 2>/dev/null | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
    [ -n "$ts" ] || continue
    ts="${ts%%.*}"; ts="${ts%Z}Z"
    [ "$ts" \< "$cutoff" ] && continue
    [ -z "$best_ts" ] || [ "$best_ts" \< "$ts" ] || continue
    mm="$(_intercom_transcript_machine "$f")"
    IFS=$'\037' read -r m mode <<<"$mm"
    [ -n "$m" ] && [ "$m" = "$here" ] && continue
    [ -z "${2:-}" ] || [ "$mode" = "$2" ] || continue
    best_ts="$ts"; best="${m}"$'\037'"${mode}"
  done < <(_intercom_agent_transcripts "$id" "$((INTERCOM_PRESENCE_WINDOW_H * 60 + 60))")
  [ -n "$best_ts" ] || return 0
  local e mins
  e="$(_intercom_epoch_utc "$best_ts")"
  [ -n "$e" ] || return 0
  mins=$(( ($(_intercom_now) - e) / 60 )); [ "$mins" -ge 0 ] || mins=0
  printf '%s\037%s\n' "$mins" "$best"
}

# intercom_elsewhere_line <identity> [<seen>] — what the sender may truthfully
# say when no session of that agent is live here: where one was last active, if
# anywhere in the window, and how the letter reaches it. <seen> is the caller's
# own `intercom_seen_elsewhere` output when it already has it.
intercom_elsewhere_line() {
  local seen="${2-}" mins m mode
  [ $# -ge 2 ] || seen="$(intercom_seen_elsewhere "$1")"
  if [ -z "$seen" ]; then
    printf 'no live session on this machine, and none active on another in the last %s h — it waits for their next `check`' "$INTERCOM_PRESENCE_WINDOW_H"
    return 0
  fi
  IFS=$'\037' read -r mins m mode <<<"$seen"
  if [ -z "$m" ]; then
    printf 'no live session on this machine — a session not live here wrote its transcript %s ago (its machine is not recorded); it cannot be woken from here' "$(_intercom_ago "$mins")"
  elif [ "$mode" = focused ]; then
    printf 'no live session on this machine — on `%s` a focused one was active %s ago; it cannot be woken from here and reads mail only when asked' "$m" "$(_intercom_ago "$mins")"
  elif [ "$mode" = mail ]; then
    printf 'no live session on this machine — on `%s` its intercom session was active %s ago; it cannot be woken from here and takes the letter at its next check' "$m" "$(_intercom_ago "$mins")"
  else
    printf 'no live session on this machine — on `%s` one was active %s ago; it cannot be woken from here: the letter reaches it as one line with your next message there, or at its next `check`' "$m" "$(_intercom_ago "$mins")"
  fi
}

# intercom_vdx_host_mark — " (vdx `<host>`)" for the start line when this session
# runs under vdx, which knows the machine by another name than the system does
# (`VDX_HOST`, a short name of vdx's own), and `vdx ai@<host>` takes that
# one. Nothing otherwise, or when the name is not a plain host name.
intercom_vdx_host_mark() {
  case "${VDX_HOST:-}" in
    ''|*[!A-Za-z0-9._-]*) return 0 ;;
  esac
  printf ' (vdx `%s`)' "$VDX_HOST"
}

# _intercom_transcript_vdx_host <transcript> — the vdx host the last start line of
# this plugin in that transcript names; nothing when it names none.
_intercom_transcript_vdx_host() {
  { _intercom_transcript_line last-start-vdx "$1" \
      || _intercom_start_lines "$1" | LC_ALL=C grep -E '(🪪 You are|INCOMPLETE for) `[^`]*` on `[^`]*` \(vdx `' | tail -1; } \
    | LC_ALL=C sed -nE 's/.*(🪪 You are|INCOMPLETE for) `[^`]*` on `[^`]*` \(vdx `([A-Za-z0-9._-]+)`\).*/\2/p'
}

# intercom_remote_start <identity> — "<vdx host><US><checkout><US><machine>" of that
# agent on another machine: from its latest transcript there in the last 14 days
# whose start line names a vdx host (intercom-work-list-and-deferral, DL #6).
# Nothing when there is none — a transcript started before the start line named the
# host included. The checkout is that session's `cwd`, a path on that machine.
intercom_remote_start() {
  local id="$1" here f cwd mm m mode host best="" best_t=0 t
  here="$(_intercom_machine_name)"
  while IFS=$'\t' read -r f cwd; do
    [ -n "$f" ] || continue
    mm="$(_intercom_transcript_machine "$f")"
    IFS=$'\037' read -r m mode <<<"$mm"
    [ -n "$m" ] && [ "$m" != "$here" ] || continue
    host="$(_intercom_transcript_vdx_host "$f")"
    [ -n "$host" ] || continue
    t="$(stat -f %m "$f" 2>/dev/null || stat -c %Y "$f" 2>/dev/null || echo 0)"
    [ "$t" -gt "$best_t" ] || continue
    best_t="$t"; best="${host}"$'\037'"${cwd}"$'\037'"${m}"
  done < <(_intercom_agent_transcripts "$id" $((14 * 24 * 60)) own)
  [ -z "$best" ] || printf '%s\n' "$best"
}

# intercom_remote_start_cmd <vdx host> <checkout> — the line that starts that
# agent's intercom session on the other machine, the path single-quoted.
intercom_remote_start_cmd() {
  printf 'vdx ai@%s %s --intercom --detach' "$1" "$(intercom_sq "$2")"
}

# intercom_wake_choice <identity> [<live>] — one line, or nothing when no
# session of that agent is live here. <live> is the caller's own
# `intercom_live_sessions` output when it already has it: every caller prints
# the live list first, and reading the session files twice doubled the cost of
# a send (counted 2026-10-04: +786 jq launches in the intercom suite). Fields are joined by the unit separator (\037), not
# TAB: TAB is whitespace to `read`, and the empty fields of "wait" would collapse.
#   "wake<US><name><US><status><US><why><US><mode><US><sessionId>"   wake this one session
#   "wait<US><US><US><why>"                           wake nobody here
# <mode> is `mail` when the session is the project's intercom session and `hq` when
# it is its HQ session: the pointer into either says "handle it", not "not urgent".
#
# A live intercom session here comes first, before the owner's last turn and the
# quiet window: nobody sits at it (intercom-session-wake, DL #4). Two of them
# on one machine should not happen; the most recently active one is taken.
intercom_wake_choice() {
  local id="$1" live="${2-}" turns top_ts top_sid name status sid upd mode
  [ $# -ge 2 ] || live="$(intercom_live_sessions "$id")"
  [ -n "$live" ] || return 0
  local mail="" mail_status="" mail_sid="" mail_upd=-1 u
  while IFS=$'\t' read -r name status sid mode upd; do
    [ "$mode" = mail ] || continue
    case "$upd" in ''|*[!0-9]*) u=0 ;; *) u="$upd" ;; esac
    if [ "$u" -gt "$mail_upd" ]; then mail="$name"; mail_status="$status"; mail_sid="$sid"; mail_upd="$u"; fi
  done <<<"$live"
  if [ -n "$mail" ]; then
    local stalled=""
    if [ "$mail_status" = waiting ] && [ "$mail_upd" -gt 0 ]; then
      stalled=$(( ($(_intercom_now) - mail_upd / 1000) / 60 ))
      [ "$stalled" -ge "$INTERCOM_STALLED_MIN" ] || stalled=""
    fi
    if [ -n "$stalled" ]; then
      printf 'wait\037\037\037the intercom session %s of `%s` has stood waiting for %s min — a prompt or a limit screen nobody answers, so a wake reaches nobody; the letter waits. Tell the user once: closing that session lets the next send start a fresh one\n' \
        "$mail" "$id" "$stalled"
      return 0
    fi
    printf 'wake\037%s\037%s\037the intercom session of `%s` — nobody sits at it, so it is woken at once\037mail\037%s\n' \
      "$mail" "$mail_status" "$id" "$mail_sid"
    return 0
  fi
  # An intercom session the owner started or joined (vdx 0.48.0, @vdx_stays): its
  # letters are its work and the owner may be at it, the pair an HQ session has, so
  # it is woken the same way — idle at once, busy or waiting on the owner not, and
  # nobody else in its place (intercom-session-stays, DL #4).
  local stays="" stays_status="" stays_sid="" stays_best=-1 stays_engaged
  while IFS=$'\t' read -r name status sid mode upd; do
    [ "$mode" = stays ] || continue
    case "$upd" in ''|*[!0-9]*) u=0 ;; *) u="$upd" ;; esac
    if [ "$u" -gt "$stays_best" ]; then stays="$name"; stays_status="$status"; stays_sid="$sid"; stays_best="$u"; fi
  done <<<"$live"
  if [ -n "$stays" ]; then
    if stays_engaged="$(_intercom_engaged "$stays_status" "")"; then
      printf 'wait\037\037\037the intercom session of `%s`, %s, which the owner started or joined, is %s — the owner is likely at it; the letter reaches it as one line with their next message there\n' \
        "$id" "$stays" "$stays_engaged"
      return 0
    fi
    printf 'wake\037%s\037%s\037the intercom session of `%s`, which the owner started or joined — its letters are its work, so it is woken at once while idle\037stays\037%s\n' \
      "$stays" "$stays_status" "$id" "$stays_sid"
    return 0
  fi
  # A live HQ session comes next (hq-session-quiet, DL #4): while it lives the
  # ordinary sessions of the project are working ones and are not woken at all,
  # wherever the owner typed last. Its letters are its work, so an idle one is woken
  # at once, with no quiet window (hq-session-active, DL #2): asked without a stamp,
  # idle is no verdict. Busy or waiting on the owner, the letter waits for it and no
  # other is woken instead.
  local hq="" hq_status="" hq_upd="" hq_sid="" hq_best=-1 hq_engaged
  while IFS=$'\t' read -r name status sid mode upd; do
    [ "$mode" = hq ] || continue
    case "$upd" in ''|*[!0-9]*) u=0 ;; *) u="$upd" ;; esac
    if [ "$u" -gt "$hq_best" ]; then hq="$name"; hq_status="$status"; hq_upd="$upd"; hq_sid="$sid"; hq_best="$u"; fi
  done <<<"$live"
  if [ -n "$hq" ]; then
    if hq_engaged="$(_intercom_engaged "$hq_status" "")"; then
      printf 'wait\037\037\037the HQ session of `%s`, %s, is %s — the owner is likely at it; the letter reaches it as one line with their next message there\n' \
        "$id" "$hq" "$hq_engaged"
      return 0
    fi
    printf 'wake\037%s\037%s\037the HQ session of `%s` — its letters are its work, and its ordinary sessions are quiet while it lives\037hq\037%s\n' \
      "$hq" "$hq_status" "$id" "$hq_sid"
    return 0
  fi
  turns="$(intercom_owner_turns "$id")"
  # A turn the owner typed into a focused session here says where the owner
  # is, not where mail may go: that turn is passed over, and the next one
  # decides. Looked up only when the turn is in no session the wake may choose,
  # so a send that finds the owner where it can wake costs nothing more.
  local passed=""
  while IFS=$'\t' read -r top_ts top_sid; do
    [ -n "$top_sid" ] || continue
    if ! printf '%s\n' "$live" | awk -F '\t' -v s="$top_sid" '$3 == s { f = 1 } END { exit !f }' \
       && _intercom_sid_focused_here "$top_sid"; then
      passed=1
      continue
    fi
    # One conversation can be open on both machines (measured 2026-10-04: one
    # agent's two sessions shared a sessionId and a transcript written from
    # both sides), and then its transcript cannot say where the turn was
    # typed. The session file can: it is each machine's own, and a turn typed
    # here moves this session's status. A status that last moved before the
    # turn means the turn went into the same conversation elsewhere. No stamp
    # in the file — no verdict from it.
    local top_epoch
    top_epoch="$(_intercom_epoch_utc "$top_ts")"
    while IFS=$'\t' read -r name status sid mode upd; do
      if [ -n "$sid" ] && [ "$sid" = "$top_sid" ]; then
        case "$upd" in
          ''|*[!0-9]*) ;;
          *) if [ -n "$top_epoch" ] && [ $((upd / 1000)) -lt $((top_epoch - 5)) ]; then
               printf 'wait\037\037\037your last turn in `%s` (%s) went into the same conversation on another machine — %s here has not moved since; the letter waits for that one\n' \
                 "$id" "$top_ts" "$name"
               return 0
             fi ;;
        esac
        # Where the owner typed last is where they may be now: that session is
        # not swapped for another when it is engaged — the letter waits for it.
        local engaged
        if engaged="$(_intercom_engaged "$status" "$upd")"; then
          printf 'wait\037\037\037your last turn in `%s` (%s) was in %s, which is %s — you are likely at it; the letter reaches it as one line with your next message there\n' \
            "$id" "$top_ts" "$name" "$engaged"
          return 0
        fi
        printf 'wake\037%s\037%s\037your last turn in `%s` was there (%s)\037plain\037%s\n' "$name" "$status" "$id" "$top_ts" "$sid"
        return 0
      fi
    done <<<"$live"
    # The session that runs this very command is in no list of live ones, for nobody wakes
    # itself; it is no closed one (intercom-session-start-counts-as-user-turn, Sidetrack #1).
    if [ "$top_sid" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then
      printf 'wait\037\037\037your last turn in `%s` (%s) was in this very session, the one running this command — it needs no wake, and no other is woken in its place\n' \
        "$id" "$top_ts"
      return 0
    fi
    # Not live here: on another machine, closed here, or started where nothing
    # recorded the machine. The default said "not on this machine" of all three,
    # a closed session of this one included (intercom-session-stays, Sidetrack #1).
    local where="a session whose transcript does not say its machine" tf mm m mode
    for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$top_sid".jsonl; do
      [ -f "$tf" ] || continue
      mm="$(_intercom_transcript_machine "$tf")"
      IFS=$'\037' read -r m mode <<<"$mm"
      if [ "$m" = "$(_intercom_machine_name)" ]; then where="a session of this machine that is no longer live"
      elif [ -n "$m" ]; then where="a session on \`$m\`"
      fi
      break
    done
    printf 'wait\037\037\037your last turn in `%s` (%s) was in %s — the letter waits for it\n' \
      "$id" "$top_ts" "$where"
    return 0
  done <<<"$turns"
  # No presence: the most recently active live session (its file's status
  # stamp), the first listed on a tie or when the harness writes none — among
  # those nobody may be at. When every one is engaged, the letter waits.
  local best="" best_upd=-1 best_status="" best_sid="" why engaged skipped="" u
  while IFS=$'\t' read -r name status sid mode upd; do
    if engaged="$(_intercom_engaged "$status" "$upd")"; then
      skipped="${skipped:+$skipped; }$name is $engaged"
      continue
    fi
    case "$upd" in ''|*[!0-9]*) u=0 ;; *) u="$upd" ;; esac
    if [ "$u" -gt "$best_upd" ]; then best="$name"; best_status="$status"; best_sid="$sid"; best_upd="$u"; fi
  done <<<"$live"
  if [ -z "$best" ]; then
    printf 'wait\037\037\037%s — the letter reaches one as a line with your next message there\n' "$skipped"
    return 0
  fi
  if [ -n "$passed" ]; then
    why="your last turn in \`$id\` was in a focused session, which nobody wakes — one session here, the most recently active"
  else
    why="no turn of yours in \`$id\` in the last $INTERCOM_PRESENCE_WINDOW_H h — one session here, the most recently active"
  fi
  [ -z "$skipped" ] || why="$why; passed over: $skipped"
  printf 'wake\037%s\037%s\037%s\037plain\037%s\n' "$best" "$best_status" "$why" "$best_sid"
}

# ---------------------------------------------------------------------------
# Taken (docs/tasks/intercom-wake-one-machine, DL #3). Two sessions that each
# find the same letter by themselves both start on it — the wake picks one, but
# `check` and session start are not the wake. A session that takes a letter
# writes `taken: <machine>/<session> session:<id> <time>` into its envelope; the store
# carries it to the other machine within about a minute, and pickup, reply and
# the wake respect it. Two takes inside that minute leave a sync conflict copy
# of the letter — visible, and the race the mark narrows rather than closes.
# ---------------------------------------------------------------------------

# _intercom_taker [--sid] — who this session is, as the mark records it:
# `<machine>/<session name>`, or `<machine>` where the harness names no session.
# The name is for people: the harness derives it, two live sessions of one project
# here may share it, and `--resume` gives the same session a new one
# (docs/tasks/intercom-session-by-id). With --sid ` session:<id>` follows the name,
# and that is what tells sessions apart. Only beside a name, that is where a session
# file names this session: an id no file carries is never found live, and the mark
# would read as gone the moment it is written.
_intercom_taker() {
  local m name="" f
  m="$(_intercom_machine_name)"
  if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && command -v jq >/dev/null 2>&1; then
    for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json; do
      [ -f "$f" ] || continue
      case "${f##*/}" in *.sync-conflict-*) continue ;; esac
      name="$(jq -r --arg s "$CLAUDE_CODE_SESSION_ID" 'select(.sessionId == $s) | .name // empty' "$f" 2>/dev/null)"
      [ -n "$name" ] && break
    done
  fi
  if [ -z "$name" ]; then
    printf '%s' "$m"
  elif [ "${1:-}" = --sid ] && _intercom_sid_ok "$CLAUDE_CODE_SESSION_ID"; then
    printf '%s/%s session:%s' "$m" "$name" "$CLAUDE_CODE_SESSION_ID"
  else
    printf '%s/%s' "$m" "$name"
  fi
}

# _intercom_sid_ok <id> — only what a session id looks like: it comes from a file
# anyone may write, and it names transcript files below.
_intercom_sid_ok() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac; }

# A mark reads `<who> [session:<id>] <time>` (intercom-session-by-id, DL #4). The id
# sits between the two, so a session started on an older version — `who` its first
# word, the time its last — reads a new mark as it read the old ones.
intercom_mark_time() { printf '%s' "${1##* }"; }

# intercom_mark_sid <mark> — the session id the mark carries; nothing for a mark
# written before marks carried one, or one whose id is malformed.
intercom_mark_sid() {
  local s
  case " $1 " in *" session:"*) ;; *) return 0 ;; esac
  s="${1#* session:}"; s="${s%% *}"
  _intercom_sid_ok "$s" && printf '%s' "$s"
  return 0
}

# intercom_mark_mine <mark> — this session wrote it: by the id where the mark
# carries one — a namesake is not this session, a resumed session still is — and
# by `who` for a mark of the old form, as before.
intercom_mark_mine() {
  local sid
  sid="$(intercom_mark_sid "$1")"
  if [ -n "$sid" ]; then
    [ "$sid" = "${CLAUDE_CODE_SESSION_ID:-}" ]
    return
  fi
  [ "${1%% *}" = "$(_intercom_taker)" ]
}

# ---------------------------------------------------------------------------
# One letter, two marks (docs/tasks/intercom-take-race). A mark travels to the other
# machine for seconds or for a quarter of an hour, so two sessions can both take a
# letter. What is left then is on disk: Syncthing keeps two edits as two files, the
# letter and `<slug>.sync-conflict-*`, and an edit against an archive leaves a copy in
# the inbox beside the archived one. Both machines get the same files, so both read the
# same answer from them: an archived copy means the letter is closed, else it belongs
# to the earliest mark, and to the smaller mark text when the second is the same.
# Only the session the letter belongs to writes there; two writers would split it again.
# ---------------------------------------------------------------------------

# intercom_same_letter <file> <file> — one letter in two files: `created:`, `from:`,
# `slug:` and the body are equal. The rest of the envelope is what sessions write.
_intercom_letter_core() {
  awk 'NR == 1 && $0 == "---" { infm = 1; next }
       infm && /^created:/ { c = $0 } infm && /^from:/ { f = $0 } infm && /^slug:/ { s = $0 }
       infm { if ($0 == "---") { infm = 0; print c; print f; print s }; next }
       { print }' "$1" 2>/dev/null
}
intercom_same_letter() {
  [ -n "$(intercom_fm_field "$1" created)" ] || return 1
  cmp -s <(_intercom_letter_core "$1") <(_intercom_letter_core "$2")
}

# _intercom_same_envelope <file> <file> — `created:`, `from:` and `slug:` are equal.
_intercom_same_envelope() {
  local k v
  for k in created slug from; do
    v="$(intercom_fm_field "$1" "$k")"
    [ "$v" = "$(intercom_fm_field "$2" "$k")" ] || return 1
    [ -n "$v" ] || [ "$k" = from ] || return 1
  done
}

# _intercom_letter_base <file> — its name without `.md` and without Syncthing's suffix.
_intercom_letter_base() { local b="${1##*/}"; b="${b%.md}"; printf '%s' "${b%%.sync-conflict-*}"; }

# intercom_letter_copies <letter> — the other files of the same letter in its folder.
# One path a line, and _ic_settle removes what is listed: a name with a line break in it
# would come out as two paths, so it is passed over.
intercom_letter_copies() {
  local d="${1%/*}" b f
  b="${1##*/}"; b="${b%.md}"; b="${b%%.sync-conflict-*}"
  for f in "$d/$b.md" "$d/$b".sync-conflict-*.md; do
    case "$f" in *$'\n'*) continue ;; esac
    [ -f "$f" ] && ! [ "$f" -ef "$1" ] && intercom_same_letter "$1" "$f" && printf '%s\n' "$f"
  done
  return 0
}

# _intercom_done_find <inbox letter> — what the archive holds of that letter, in two
# variables, so that a caller asking about a whole inbox pays no process per letter:
#   _IC_DONE_SAME    the same letter, body too: closed, this file is what sync brought back
#   _IC_DONE_EARLIER the same envelope (created, from, slug) with another body, the last
#                    one archived: the letter was closed, and came back with new text
#                    (letter-back-after-archive, DL #1: a letter its sender adds lines to
#                    until it is taken, taken meanwhile on the other machine). Those lines
#                    are nowhere else, so such a letter is work, never a leftover.
# Only files of the letter's own name are opened: the archive is not read.
_intercom_done_find() {
  local d="${1%/*}/_done" b f
  _IC_DONE_SAME="" _IC_DONE_EARLIER=""
  b="${1##*/}"; b="${b%.md}"; b="${b%%.sync-conflict-*}"
  for f in "$d/$b".*md; do
    [ -f "$f" ] || continue
    if intercom_same_letter "$1" "$f"; then _IC_DONE_SAME="$f"; _IC_DONE_EARLIER=""; return 0; fi
    _intercom_same_envelope "$1" "$f" || continue
    [ -n "$_IC_DONE_EARLIER" ] && [ "$_IC_DONE_EARLIER" -nt "$f" ] || _IC_DONE_EARLIER="$f"
  done
  return 0
}

# intercom_done_copy <inbox letter> — the same letter in the archive, or nothing.
intercom_done_copy() {
  _intercom_done_find "$1"
  [ -z "$_IC_DONE_SAME" ] || printf '%s\n' "$_IC_DONE_SAME"
}

# intercom_done_earlier <inbox letter> — its earlier text in the archive, or nothing.
intercom_done_earlier() {
  _intercom_done_find "$1"
  [ -z "$_IC_DONE_EARLIER" ] || printf '%s\n' "$_IC_DONE_EARLIER"
}

# intercom_leftover <inbox letter> — closed already, a copy sync brought back.
intercom_leftover() { _intercom_done_find "$1"; [ -n "$_IC_DONE_SAME" ]; }

# intercom_letter_mark <letter> — the `taken:` mark of the session it belongs to: the
# earliest among the letter and its copies; nothing when no file of it carries one.
# A mark that also stands on the letter's earlier text in the archive closed that text
# and came back with the file: it holds nothing any more.
intercom_letter_mark() {
  local copies f m spent=""
  copies="$(intercom_letter_copies "$1")"
  _intercom_done_find "$1"
  [ -z "$_IC_DONE_EARLIER" ] || spent="$(intercom_fm_field "$_IC_DONE_EARLIER" taken)"
  if [ -z "$copies" ]; then
    m="$(intercom_fm_field "$1" taken)"
    [ -z "$m" ] || [ "$m" = "$spent" ] || printf '%s\n' "$m"
    return 0
  fi
  while IFS= read -r f; do
    m="$(intercom_fm_field "$f" taken)"
    [ -z "$m" ] || [ "$m" = "$spent" ] || printf '%s\t%s\n' "${m##* }" "$m"
  done <<<"$1"$'\n'"$copies" | LC_ALL=C sort | head -1 | cut -f2-
}

# intercom_taken_list <sessionId> — the letters that session has taken and not closed,
# one a line. Its mark is not enough: `take --force` on the other machine, or an archive
# there, leaves no file here that says this session had the letter.
intercom_taken_list() { printf '%s/vdm-intercom-taken-%s/%s' "${TMPDIR:-/tmp}" "$UID" "$1"; }

# intercom_taken_note add|rm <identity>/<slug> — keep that list for this session.
intercom_taken_note() {
  local f rest
  _intercom_sid_ok "${CLAUDE_CODE_SESSION_ID:-}" || return 0
  f="$(intercom_taken_list "$CLAUDE_CODE_SESSION_ID")"
  intercom_private_dir "${f%/*}" || return 0
  rest="$(grep -vxF -- "$2" "$f" 2>/dev/null)"
  { [ -z "$rest" ] || printf '%s\n' "$rest"; [ "$1" != add ] || printf '%s\n' "$2"; } > "$f" 2>/dev/null
}

# intercom_own_note add|has <slug> — the notes this session wrote to its own project. The
# envelope of a note names no author, so when a topic is named on it afterwards this is
# what says whose it is (intercom-reply-own-project-session, DL #2).
intercom_own_note() {
  local f
  _intercom_sid_ok "${CLAUDE_CODE_SESSION_ID:-}" || return 1
  f="${TMPDIR:-/tmp}/vdm-intercom-notes-$UID/$CLAUDE_CODE_SESSION_ID"
  intercom_private_dir "${f%/*}" || return 1
  if [ "$1" = has ]; then grep -qxF -- "$2" "$f" 2>/dev/null; return; fi
  printf '%s\n' "$2" >> "$f" 2>/dev/null
}

# intercom_lost <identity>/<slug> — a letter this session took, and whose it is now:
# "held<US><mark>" another session's, "closed<US><mark>" archived by another session.
# Nothing while it is this session's, or nobody's.
intercom_lost() {
  local d f done_f m
  d="$(intercom_inbox_dir "${1%%/*}")"; f="$d/${1#*/}.md"
  if [ -f "$f" ]; then
    done_f="$(intercom_done_copy "$f")"
    if [ -z "$done_f" ]; then
      m="$(intercom_letter_mark "$f")"
      [ -z "$m" ] || intercom_mark_mine "$m" || printf 'held\037%s' "$m"
      return 0
    fi
  else
    done_f=""
    for f in "$d/_done/${1#*/}".*md; do
      [ -f "$f" ] || continue
      m="$(intercom_fm_field "$f" taken)"
      [ -z "$m" ] || ! intercom_mark_mine "$m" || return 0
      done_f="$f"
    done
    [ -n "$done_f" ] || return 0
  fi
  m="$(intercom_fm_field "$done_f" taken)"
  [ -n "$m" ] && intercom_mark_mine "$m" || printf 'closed\037%s' "$m"
}

# intercom_taken_elsewhere <letter> — prints the mark when the letter is taken by
# someone other than this session; silent otherwise.
intercom_taken_elsewhere() {
  local mark
  mark="$(intercom_letter_mark "$1")"
  [ -n "$mark" ] || return 0
  intercom_mark_mine "$mark" && return 0
  printf '%s' "$mark"
}

# ---------------------------------------------------------------------------
# A mention gone stale (docs/tasks/intercom-stale-mention). A session tells the
# owner «the letter X waits for your word», another session takes X a minute later,
# and the sentence stays the last thing on the screen, read as a question that no
# longer exists. It was true when said, so no rule of text can help. The pair on
# disk: the time of a session's last answer in its transcript against the time in
# the letter's `taken:` mark. An answer before the mark that names the letter has
# gone stale; one after it means the session has spoken since, so the signal goes
# out by itself and nothing is stored.
# ---------------------------------------------------------------------------
INTERCOM_REPLY_TAIL=400

# intercom_last_reply <transcript> — "<timestamp><TAB><text>" of the session's last
# answer: every text of its last turn, on one line. A record that only carries a
# tool's result does not start a turn, and on the owner's message the turn before
# it is the one on the screen, whether or not that message is in the file yet.
intercom_last_reply() {
  [ -f "$1" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  tail -n "$INTERCOM_REPLY_TAIL" "$1" | LC_ALL=C grep -E '"type":"(assistant|user)"' | jq -Rr '
    fromjson? | select(.isSidechain != true) |
    if .type == "assistant" then
      ([(.message.content // [])[]? | select(type == "object" and .type == "text") | .text] | join(" ") | gsub("[\\n\\t]"; " ")) as $t
      | if $t == "" then empty else "A\t\(.timestamp // "")\t\($t)" end
    elif .type == "user" and .isMeta != true
         and ((.message.content | if type == "array" then any(.[]; .type == "tool_result") else false end) | not) then "U"
    else empty end' 2>/dev/null | awk -F '\t' '
      $1 == "U" { if (cur != "") { prev = cur; prev_t = cur_t; cur = "" } next }
      $1 == "A" { cur_t = $2; cur = (cur == "" ? $3 : cur " " $3) }
      END { if (cur != "") printf "%s\t%s\n", cur_t, cur; else if (prev != "") printf "%s\t%s\n", prev_t, prev }'
}

# intercom_reply_time <intercom_last_reply line> — its time as a mark writes one.
intercom_reply_time() {
  local ts="${1%%$'\t'*}"
  ts="${ts%%.*}"
  printf '%s' "${ts%Z}Z"
}

# intercom_reply_names <text> <slug> — the text names that letter, as a whole word:
# `hq-session` is not named by `hq-session-quiet`.
intercom_reply_names() {
  local esc
  # `[.` would open a collating element in a bracket expression, so `[` goes last.
  esc="$(printf '%s' "$2" | sed 's|[].*^$\\[]|\\&|g')"
  [ -n "$esc" ] || return 1
  printf '%s' "$1" | LC_ALL=C grep -qE "(^|[^A-Za-z0-9_-])${esc}([^A-Za-z0-9_-]|\$)"
}

# intercom_stale_sessions <identity> <slug> <time> [<session id to skip>] — "<name><US><status><US><sessionId>"
# of every live session of that agent here, other than this one, whose last answer
# was written before <time> and names <slug>. Not an intercom session: nobody sits
# at it. A focused one is: the sentence on its screen is its own. Skipped by id: a
# namesake of the session skipped hears like any other (intercom-session-by-id).
intercom_stale_sessions() {
  local id="$1" slug="$2" when="$3" skip="${4:-}" pid name status sid mode upd tf reply
  while IFS=$'\037' read -r pid name status sid mode upd; do
    [ -n "$sid" ] && [ "$mode" != mail ] && [ "$sid" != "$skip" ] || continue
    for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$sid".jsonl; do
      [ -f "$tf" ] || continue
      reply="$(intercom_last_reply "$tf")"
      [ -n "$reply" ] && [ "$(intercom_reply_time "$reply")" \< "$when" ] || break
      intercom_reply_names "${reply#*$'\t'}" "$slug" && printf '%s\037%s\037%s\n' "$name" "$status" "$sid"
      break
    done
  done <<<"$(_intercom_session_rows "$id")"
}

# Nobody removes the mark when its session ends, and read as if its session
# were alive it held letters for good: `check` said "leave it to that session",
# `sent` said "in work" (docs/tasks/intercom-taken-by-gone-session, DL #1, #3).
#
# _intercom_session_live_here <name> — a session by that name is live on this
# machine: a session file that is not a sync conflict, its pid answers
# `kill -0`, and the socket it names, if it names one, exists — a pid can pass
# to another process, the socket goes with its session. Focused and intercom
# sessions count: this asks whether the holder of a mark is alive, not whom to
# wake (DL #2). With no jq it cannot tell, and says live: calling a live session
# gone hands its letter to a second session, the double work the mark is for.
# Only for a mark with no session id: a name may belong to two live sessions, or
# to none any more while its session goes on under another (intercom-session-by-id).
_intercom_session_live_here() {
  local f pid sock
  command -v jq >/dev/null 2>&1 || return 0
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    IFS=$'\037' read -r pid sock < <(
      jq -r --arg n "$1" 'select(.name == $n) | [(.pid // "" | tostring), (.messagingSocketPath // "")] | join("\u001f")' \
        "$f" 2>/dev/null
    ) || continue
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -0 "$pid" 2>/dev/null || continue
    [ -z "$sock" ] || [ -S "$sock" ] || continue
    return 0
  done
  return 1
}

# intercom_mark_state <mark> — what the holder of a `taken:` mark is now:
#   self                              this session;
#   live<US><name>                    live on this machine, under the name it has now —
#                                     after `--resume` not the one in the mark;
#   away<US><machine><US><minutes>    by its id, written on another machine inside the
#                                     presence window: the same conversation, open there;
#   gone                              a session of this machine that is not live;
#   unsure                            a mark of this machine with no session id, and no
#                                     live session by its name: a session resumed under a
#                                     new name is not found by its old one — not checked,
#                                     and no ground to call it gone (intercom-session-by-id, DL #3);
#   unchecked                         another machine, or a mark with no session name —
#                                     not checked from here.
# By the id where the mark carries one (DL #4), so a namesake live here neither
# keeps a gone session's letter nor passes for this session.
intercom_mark_state() {
  local who="${1%% *}" m name sid st
  intercom_mark_mine "$1" && { printf 'self'; return 0; }
  case "$who" in
    */*) m="${who%%/*}"; name="${who#*/}" ;;
    *)   printf 'unchecked'; return 0 ;;
  esac
  sid="$(intercom_mark_sid "$1")"
  if [ -n "$sid" ]; then
    st="$(intercom_session_state "$sid")"
    case "$st" in
      live*) st="${st#live$'\037'}"; printf 'live\037%s' "${st%%$'\037'*}"; return 0 ;;
      away*) printf '%s' "$st"; return 0 ;;
    esac
    # Silence on another machine past the window is no end of a session there.
    if [ "$m" = "$(_intercom_machine_name)" ]; then printf 'gone'; else printf 'unchecked'; fi
    return 0
  fi
  [ "$m" = "$(_intercom_machine_name)" ] || { printf 'unchecked'; return 0; }
  if _intercom_session_live_here "$name"; then printf 'live\037%s' "$name"; else printf 'unsure'; fi
}

# _intercom_mark <letter> <taken value> <deferred value> — rewrite the two
# marks of the envelope: each key dropped, then written again when its value is
# not empty. One writer for take and release, so neither can leave the other's
# key behind half-written.
_intercom_mark() {
  local f="$1" taken="$2" deferred="$3" tmp
  [ -f "$f" ] || return 1
  tmp="$(_intercom_mktemp 2>/dev/null)" || return 1
  awk -v taken="$taken" -v deferred="$deferred" '
    NR == 1 && $0 == "---" { infm = 1; print; next }
    infm && $0 == "---"    {
      if (taken != "")    print "taken: " taken
      if (deferred != "") print "deferred: " deferred
      infm = 0; print; next
    }
    infm && /^(taken|deferred):/ { next }
    { print }
  ' "$f" > "$tmp" 2>/dev/null && head -1 "$tmp" | grep -q '^---$' \
    && cat "$tmp" > "$f" && rm -f "$tmp" && return 0
  rm -f "$tmp"
  return 1
}

# intercom_take <letter> — write this session's mark into the envelope, in
# place of any earlier one. The caller has already decided it may. A letter
# taken again is in work again, so a `deferred:` note left by a release goes.
intercom_take() {
  [ -f "$1" ] || return 1
  _intercom_mark "$1" "$(_intercom_taker --sid) $(date -u +%Y-%m-%dT%H:%M:%SZ)" "" \
    && grep -q '^taken: ' "$1"
}

# intercom_release <letter> [note] — drop the taken mark; with a note, write
# `deferred: <time> <note>` in its place: the letter was taken, looked at, and
# waits for something outside the inbox (a demo project's agent, 2026-10-24: a letter asking
# for a change only after another agent's move, which had not happened yet; the
# mark was removed by hand with `sed`, past the scripts). The note is one line.
intercom_release() {
  local note
  note="$(printf '%s' "${2:-}" | tr '\n\r\t' '   ' | sed 's/  */ /g; s/^ //; s/ $//')"
  [ -z "$note" ] || note="$(date -u +%Y-%m-%dT%H:%M:%SZ) $note"
  _intercom_mark "$1" "" "$note"
}

# ---------------------------------------------------------------------------
# The topic of a focused session (docs/tasks/intercom-focused-topic, DL #2–#5).
# The owner, 2026-10-27: a focused session keeps to its topic, and a letter on
# that topic it may read and be woken with; the other sessions of the project
# leave such a letter alone. Misses both ways are expected, and are counted.
#
# vdx keeps the topic as the tmux option `@vdx_topic` of the agent's pane (vdx
# 0.59; of its tmux session before that, since 0.41.0). The way there starts at the agent's process: its
# environment carries TMUX (the server's socket first) and TMUX_PANE, and tmux
# resolves the option from the pane. Read from the environment like the mode,
# so nothing is stored and nothing of vdx's is called. `-u`: without it and a
# UTF-8 locale tmux prints a Cyrillic topic as garbage.
#
# Who judges: the sender, who has the letter at hand — `send --topic '<topic>'`
# writes `topic:` into the envelope. A focused session that read every letter
# to decide whether it is its own would be the leak of focus the mode is for.
# Here only strings are compared, whole: the field against the option of a
# live focused session of the recipient on THIS machine, and then against the
# topic of one on another machine, as its transcript tells it (below).
# ---------------------------------------------------------------------------

# _intercom_topic_clean <text> — one line, single spaces, no edge whitespace:
# the form a topic is written and compared in, on both sides.
_intercom_topic_clean() { printf '%s' "$1" | tr '\n\r\t' '   ' | sed 's/  */ /g; s/^ //; s/ $//'; }

# _intercom_tmux_topic <TMUX value> <TMUX_PANE value> — the session's topic as
# tmux sees it from that pane, or nothing (no tmux, no pane, no option).
_intercom_tmux_topic() {
  _intercom_topic_clean "$(_intercom_tmux_option "$1" "$2" @vdx_topic)"
}

# _intercom_tmux_option <TMUX value> <TMUX_PANE value> <option> — that option of
# that pane, or of its tmux session where the pane has none, as tmux prints it;
# nothing without tmux, a pane, or the option. One way to read every option vdx sets (@vdx_topic, @vdx_stays).
_intercom_tmux_option() {
  local sock="${1%%,*}" pane="$2"
  [ -n "$sock" ] && [ -n "$pane" ] || return 0
  command -v tmux >/dev/null 2>&1 || return 0
  tmux -S "$sock" -u display-message -p -t "$pane" "#{$3}" 2>/dev/null
}

# _intercom_pid_topic <pid> — the topic of that live process's pane.
_intercom_pid_topic() {
  local sock pane
  IFS=$'\037' read -r sock pane <<<"$(_intercom_pid_tmux "$1")"
  _intercom_tmux_topic "$sock" "$pane"
}

# _intercom_pid_stays <pid> — that live process's tmux session is marked
# @vdx_stays: an intercom session the owner started or joined.
_intercom_pid_stays() {
  local sock pane v
  IFS=$'\037' read -r sock pane <<<"$(_intercom_pid_tmux "$1")"
  v="$(_intercom_tmux_option "$sock" "$pane" @vdx_stays)"
  [ "${v//[[:space:]]/}" = 1 ]
}

# _intercom_pid_tmux <pid> — "<TMUX><US><TMUX_PANE>" of that live process, read
# from its environment.
_intercom_pid_tmux() {
  local tp
  if [ -r "/proc/$1/environ" ]; then
    tp="$(LC_ALL=C tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null \
          | awk '/^TMUX=/ { t = substr($0, 6) } /^TMUX_PANE=/ { p = substr($0, 11) } END { printf "%s\037%s", t, p }')"
  else
    tp="$(ps -wwE -p "$1" -o command= 2>/dev/null \
          | awk '{ for (i = 1; i <= NF; i++) { if ($i ~ /^TMUX=/) t = substr($i, 6); if ($i ~ /^TMUX_PANE=/) p = substr($i, 11) } }
                 END { printf "%s\037%s", t, p }')"
  fi
  printf '%s' "$tp"
}

# intercom_own_topic — this session's topic: started focused, in tmux, the
# option set. Nothing otherwise.
intercom_own_topic() {
  intercom_focused || return 0
  _intercom_tmux_topic "${TMUX:-}" "${TMUX_PANE:-}"
}

# intercom_focused_sessions <identity> [<rows>] — "name<US>status<US>sessionId<US>updated<US>topic"
# for every live focused session of that agent here other than the caller's
# own; the topic is empty for one that has none.
intercom_focused_sessions() {
  local rows="${2-}" pid name status sid mode upd
  [ $# -ge 2 ] || rows="$(_intercom_session_rows "$1")"
  while IFS=$'\037' read -r pid name status sid mode upd; do
    [ "$mode" = focused ] || continue
    printf '%s\037%s\037%s\037%s\037%s\n' "$name" "$status" "$sid" "$upd" "$(_intercom_pid_topic "$pid")"
  done <<<"$rows"
}

# intercom_topic_holder <identity> <topic> [<rows>] — "name<US>status<US>sessionId<US>updated"
# of the live focused session of that agent here whose topic is <topic>, or
# nothing. Two on one topic: the most recently active.
intercom_topic_holder() {
  local want rows="${3-}" name status sid upd topic best="" best_upd=-1 u
  want="$(_intercom_topic_clean "$2")"
  [ -n "$want" ] || return 0
  [ $# -ge 3 ] || rows="$(_intercom_session_rows "$1")"
  while IFS=$'\037' read -r name status sid upd topic; do
    [ -n "$name" ] && [ "$topic" = "$want" ] || continue
    case "$upd" in ''|*[!0-9]*) u=0 ;; *) u="$upd" ;; esac
    if [ "$u" -gt "$best_upd" ]; then best="$name"$'\037'"$status"$'\037'"$sid"$'\037'"$upd"; best_upd="$u"; fi
  done < <(intercom_focused_sessions "$1" "$rows")
  [ -z "$best" ] || printf '%s\n' "$best"
}

# A focused session on the user's other machine (docs/tasks/intercom-topic-other-machine,
# DL #2). Its tmux is out of reach, and asking over ssh would make `check` wait on a
# machine that sleeps. Its transcript is here: sync brings it, and the topic is in it —
# in the line vdx's hook puts before every message of the user's, and in the start line
# of this plugin. So a topic changed in the middle of a session is seen from its next
# message on.

# _intercom_transcript_topic <transcript> — the last topic told to that session. Read
# from the hooks' own records: a quote of the line in a conversation is not one.
_intercom_transcript_topic() {
  local t
  t="$({ _intercom_transcript_line last-topic "$1" \
        || grep -F '"hook_additional_context"' "$1" 2>/dev/null \
           | grep -E 'the topic of this focused session is «|Focused session on «' | tail -1; } \
    | jq -r '(.attachment | select(.type == "hook_additional_context") | .content)
             | if type == "array" then map(strings) | join("\n") else tostring end' 2>/dev/null \
    | sed -nE -e 's/.*the topic of this focused session is «(.*)».*/\1/p' -e 's/.*Focused session on «(.*)»: mail is not shown here.*/\1/p' \
    | tail -1)"
  _intercom_topic_clean "$t"
}

# _intercom_transcript_closed <transcript> — the session ended itself: vdx's answer to
# `vdx ai --close` is among its last records, and no start follows it.
_intercom_transcript_closed() {
  tail -n 60 "$1" 2>/dev/null | LC_ALL=C awk '
    /"hookEvent":"SessionStart"/ { c = 0 }
    /"type":"tool_result"/ && /"content":"[^"]* the focused session closes in [0-9]+ s/ { c = 1 }
    END { exit !c }'
}

# ---------------------------------------------------------------------------
# The seat of the owner at this project's HQ (intercom-ask-route-and-withdraw, DL #9):
# where a question on a letter nobody's work waits on is put. Here a live HQ session
# somebody sits at is enough. Of one on another machine only its transcript is seen, and
# an address that proves empty holds the question for half a day: there it takes a turn
# the owner typed within the hour. Measured 2026-12-27 on what was known at each ask: 8
# such sessions, all typed in again; "within 12 h" gave 13, and 5 never were.
# A letter its sender's work waits on leaves its author only for a seat the owner typed
# at within the hour, on this machine too, and only when the author has not had a turn of
# theirs for as long (DL #15): an open tab is not the owner.
# ---------------------------------------------------------------------------
INTERCOM_HQ_SEAT_MIN=60

# _intercom_mins_since <UTC time> — whole minutes from then to now, never below 0.
_intercom_mins_since() {
  local e mins
  e="$(_intercom_epoch_utc "$1")"; [ -n "$e" ] || return 1
  mins=$(( ($(_intercom_now) - e) / 60 )); [ "$mins" -ge 0 ] || mins=0
  printf '%s' "$mins"
}

# intercom_typed_ago <sessionId> — minutes since the owner typed in that session, `never`
# when its transcript holds no turn of theirs; 1 when there is no transcript to say.
intercom_typed_ago() {
  local tf ts last="" seen=1
  _intercom_sid_ok "$1" || return 1
  for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$1".jsonl; do
    [ -f "$tf" ] || continue
    seen=0; ts="$(_intercom_last_typed "$tf")"
    [[ "$ts" > "$last" ]] && last="$ts"
  done
  [ "$seen" -eq 0 ] || return 1
  if [ -z "$last" ]; then printf 'never'; else _intercom_mins_since "$last"; fi
}

# _intercom_transcript_hq <transcript> — that session was started as its project's HQ.
_intercom_transcript_hq() {
  [ -n "$(_intercom_transcript_line last-hq "$1" \
          || grep -F '"hookEvent":"SessionStart"' "$1" 2>/dev/null \
             | grep -F -e '🧷 This HQ session' -e "· this is the project's HQ session" | tail -1)" ]
}

# _intercom_hq_closed <transcript> — it ended: /exit typed there, or vdx's answer to
# `vdx ai --close`, and no start since.
_intercom_hq_closed() {
  tail -n 60 "$1" 2>/dev/null | LC_ALL=C awk '
    /"hookEvent":"SessionStart"/ { c = 0 }
    /"type":"tool_result"/ && /: the [^"]* closes in [0-9]+ s/ { c = 1 }
    /"type":"user"/ && /<command-name>\/(exit|quit)<\/command-name>/ { c = 1 }
    END { exit !c }'
}

# intercom_hq_seat <identity> [recent] — "here<US>name<US>sessionId" or
# "away<US>machine<US>minutes since the owner typed there<US>sessionId", the one they typed
# in last; nothing with none. The caller's own session is never it. With `recent` a session
# of this machine needs a turn of theirs within the hour too, and its minutes come last.
intercom_hq_seat() {
  local id="$1" need="${2:-}" here cutoff name sid mode tf ts m mins best="" best_ts=""
  cutoff="$(_intercom_iso_utc "$(( $(_intercom_now) - INTERCOM_HQ_SEAT_MIN * 60 ))")"
  while IFS=$'\037' read -r _ name _ sid mode _; do
    [ "$mode" = hq ] && _intercom_sid_ok "$sid" || continue
    ! _intercom_unattended "$sid" >/dev/null || continue
    ts=""
    for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$sid".jsonl; do
      [ -f "$tf" ] && ts="$(_intercom_last_typed "$tf")"
    done
    [ -z "$best" ] || [[ "$ts" > "$best_ts" ]] || continue
    mins=""
    if [ "$need" = recent ]; then
      [[ "$ts" > "$cutoff" ]] && mins="$(_intercom_mins_since "$ts")" || continue
    fi
    best="here"$'\037'"$name"$'\037'"$sid${mins:+$'\037'$mins}"; best_ts="$ts"
  done < <(_intercom_session_rows "$id")
  here="$(_intercom_machine_name)"
  while IFS=$'\t' read -r tf _; do
    [ -n "$tf" ] || continue
    ts="$(_intercom_last_typed "$tf")"
    [ -n "$ts" ] && [[ "$ts" > "$cutoff" ]] && [[ "$ts" > "$best_ts" ]] || continue
    IFS=$'\037' read -r m mode <<<"$(_intercom_transcript_machine "$tf")"
    [ -n "$m" ] && [ "$m" != "$here" ] && [ -z "$mode" ] || continue
    _intercom_transcript_hq "$tf" && ! _intercom_hq_closed "$tf" || continue
    mins="$(_intercom_mins_since "$ts")" || continue
    sid="${tf##*/}"; sid="${sid%.jsonl}"
    best="away"$'\037'"$m"$'\037'"$mins"$'\037'"$sid"; best_ts="$ts"
  done < <(_intercom_agent_transcripts "$id" "$((INTERCOM_HQ_SEAT_MIN + 10))" own)
  [ -z "$best" ] || printf '%s' "$best"
}

# intercom_topics_elsewhere <identity> — "<machine><US><sessionId><US><minutes ago><US><topic>"
# for each focused session of that agent on another machine that has a topic, wrote its
# transcript inside the presence window and has not closed itself. Whether it is still
# open nobody here can say, as with a session a letter answers (intercom_session_state).
intercom_topics_elsewhere() {
  local here f cwd m mode ts e mins topic
  command -v jq >/dev/null 2>&1 || return 0
  here="$(_intercom_machine_name)"
  while IFS=$'\t' read -r f cwd; do
    [ -n "$f" ] || continue
    IFS=$'\037' read -r m mode <<<"$(_intercom_transcript_machine "$f")"
    [ "$mode" = focused ] && [ -n "$m" ] && [ "$m" != "$here" ] || continue
    ! _intercom_transcript_closed "$f" || continue
    ts="$(tail -n 30 "$f" 2>/dev/null | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
    ts="${ts%%.*}"; e="$(_intercom_epoch_utc "${ts%Z}Z")"
    [ -n "$e" ] || continue
    mins=$(( ($(_intercom_now) - e) / 60 )); [ "$mins" -ge 0 ] || mins=0
    [ "$mins" -le $((INTERCOM_PRESENCE_WINDOW_H * 60)) ] || continue
    topic="$(_intercom_transcript_topic "$f")"
    [ -n "$topic" ] || continue
    cwd="${f##*/}"
    printf '%s\037%s\037%s\037%s\n' "$m" "${cwd%.jsonl}" "$mins" "$topic"
  done < <(_intercom_agent_transcripts "$1" "$((INTERCOM_PRESENCE_WINDOW_H * 60 + 60))" own)
}

# intercom_topic_away <identity> <topic> — "<machine><US><sessionId><US><minutes ago>" of
# the one there on that topic, the most recently active; or nothing.
intercom_topic_away() {
  local want m sid mins topic best="" best_m=""
  want="$(_intercom_topic_clean "$2")"
  [ -n "$want" ] || return 0
  while IFS=$'\037' read -r m sid mins topic; do
    [ -n "$m" ] && [ "$topic" = "$want" ] || continue
    [ -z "$best_m" ] || [ "$mins" -lt "$best_m" ] || continue
    best="$m"$'\037'"$sid"$'\037'"$mins"; best_m="$mins"
  done < <(intercom_topics_elsewhere "$1")
  [ -z "$best" ] || printf '%s\n' "$best"
}

# _intercom_topic_of_line <value> <name> <topic> — <value> is a line of our own about that
# session: «<topic>» alone, or the session's name and the topic after it, in «» or not, as
# `topics` prints them. A topic inside any other text is not one.
_intercom_topic_of_line() {
  local v="$1" name="$2" topic="$3" sep=0
  v="${v#• }"; v="${v%; it cannot be woken from here}"
  [ "$v" != "«${topic}»" ] || return 0
  [ -n "$name" ] || return 1
  case "$v" in "$name"*) v="${v#"$name"}" ;; *) return 1 ;; esac
  while :; do
    [ "$v" != "«${topic}»" ] || return 0
    [ "$sep" -eq 0 ] || [ "$v" != "$topic" ] || return 0
    case "$v" in
      " "*|":"*|","*|"-"*) v="${v#?}" ;;
      "—"*) v="${v#—}" ;;
      "–"*) v="${v#–}" ;;
      *) return 1 ;;
    esac
    sep=1
  done
}

# intercom_topic_read <identity> <value> [<rows>] — what a sender gave as a topic, against
# the live topics of that agent (docs/tasks/intercom-focused-topic, DL #7):
#   nothing               it is one of them, or has nothing to do with any: as written
#   "one<US><topic>"      the line `topics` prints, copied with the session's name: that topic
#   "near<US><topic>…"    it holds live topics in «», and is no line of ours: as written, and
#                         the sender is told; or two sessions' lines answer to it
# Field case (2026-12-24): name and topic were copied together, matched nothing, and the
# recipient's intercom session was started past the focused one at work on that topic.
# Topics are compared whole as before; this only reads back what we printed ourselves.
intercom_topic_read() {
  local v rows="${3-}" name status sid upd topic own m mins hits="" near="" n=0 far="" quoted=0
  v="$(_intercom_topic_clean "$2")"
  [ -n "$v" ] || return 0
  [ $# -ge 3 ] || rows="$(_intercom_session_rows "$1")"
  case "$v" in *"«"*) quoted=1 ;; esac
  own=""; [ "$(intercom_identity 2>/dev/null)" != "$1" ] || own="$(intercom_own_topic)"
  while IFS=$'\037' read -r name status sid upd topic; do
    [ -n "$topic" ] || continue
    [ "$topic" != "$v" ] || return 0
    _intercom_topic_note "$name" "$topic"
  done < <([ -z "$own" ] || printf 'this session\037\037\037\037%s\n' "$own"; intercom_focused_sessions "$1" "$rows")
  # The other machine's transcripts are read only where they can change the answer.
  if [ "$quoted" -eq 1 ] || [ "$n" -gt 0 ]; then
    while IFS=$'\037' read -r m sid mins topic; do
      [ -n "$topic" ] || continue
      [ "$topic" != "$v" ] || return 0
      name="${v#• }"
      case "$name" in "on \`$m\`, active "*" — «${topic}»"*) name="${name%%"«${topic}»"*}" ;; *) name="" ;; esac
      _intercom_topic_note "$name" "$topic"
    done < <(intercom_topics_elsewhere "$1")
  fi
  if [ "$n" -eq 1 ]; then printf 'one%s\n' "$hits"
  elif [ "$n" -gt 1 ]; then printf 'near%s\n' "$hits"
  elif [ -n "$near" ]; then printf 'near%s\n' "$near"; fi
}

# _intercom_topic_note <name> <topic> — one live topic into the counts of
# intercom_topic_read (its v, hits, n, near); two sessions on one topic are one.
_intercom_topic_note() {
  if _intercom_topic_of_line "$v" "$1" "$2"; then
    case "$hits"$'\037' in *$'\037'"$2"$'\037'*) ;; *) hits="$hits"$'\037'"$2"; n=$((n + 1)) ;; esac
  fi
  case "$v" in *"«${2}»"*)
    case "$near"$'\037' in *$'\037'"$2"$'\037'*) ;; *) near="$near"$'\037'"$2" ;; esac ;;
  esac
}

# intercom_letter_topic <letter> — whose a letter in an inbox is by its topic:
#   nothing                                  it carries no `topic:`
#   "self<US><topic>"                        this session is focused on it
#   "held<US><topic><US><holder fields>"     a live focused session here is (DL #4):
#                                            the letter is that session's, as a taken one is
#   "away<US><topic><US><machine><US><sessionId><US><minutes ago>"  one on another machine
#                                            is: that session's too, and out of reach here
#   "free<US><topic>"                        none: an ordinary letter
# The holder is derived, never written: the topic changes or the session goes,
# and the letter is ordinary again without anybody removing a mark.
intercom_letter_topic() {
  local f="$1" topic id own holder
  topic="$(_intercom_topic_clean "$(intercom_fm_field "$f" topic)")"
  [ -n "$topic" ] || return 0
  id="${f%/*}"; id="${id##*/}"
  own="$(intercom_own_topic)"
  if [ -n "$own" ] && [ "$own" = "$topic" ] && [ "$(intercom_identity 2>/dev/null)" = "$id" ]; then
    printf 'self\037%s\n' "$topic"
    return 0
  fi
  holder="$(intercom_topic_holder "$id" "$topic")"
  if [ -n "$holder" ]; then
    printf 'held\037%s\037%s\n' "$topic" "$holder"
    return 0
  fi
  holder="$(intercom_topic_away "$id" "$topic")"
  if [ -n "$holder" ]; then
    printf 'away\037%s\037%s\n' "$topic" "$holder"
  else
    printf 'free\037%s\n' "$topic"
  fi
}

# _intercom_letters_where <identity> <field> <value> — the letters in that inbox
# whose envelope field holds that value and which no session has taken, one path
# per line. One pass over the inbox: the session-start line of a focused session
# counts them.
_intercom_letters_where() {
  local files=() f
  [ -n "$3" ] || return 0
  while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(intercom_inbox_list "$1")
  [ ${#files[@]} -gt 0 ] || return 0
  _IC_WANT="$3" awk -v field="$2:" '
    function val(line, n) { v = substr(line, n); gsub(/[\t\r]/, " ", v); gsub(/  +/, " ", v); gsub(/^ +| +$/, "", v); gsub(/^"|"$/, "", v); return v }
    BEGIN {
      want = ENVIRON["_IC_WANT"]
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; first = 1; got = ""; taken = ""
        while ((getline line < f) > 0) {
          if (first) { first = 0; if (line != "---") break; continue }
          if (line == "---") break
          if (index(line, field) == 1) got = val(line, length(field) + 1)
          if (line ~ /^taken:/) taken = val(line, 7)
        }
        close(f)
        if (got == want && taken == "") print f
      }
      exit
    }' "${files[@]}" | while IFS= read -r f; do intercom_leftover "$f" || printf '%s\n' "$f"; done
}

# intercom_topic_letters <identity> <topic> — the letters on that topic no session took.
intercom_topic_letters() { _intercom_letters_where "$1" topic "$(_intercom_topic_clean "$2")"; }

# ---------------------------------------------------------------------------
# The session a letter answers (docs/tasks/intercom-hitl-via-initiator, DL #2–#4).
# A reply is addressed to a project, and in a project the intercom session was
# woken first and a focused session not at all. Field case (echelon, 2026-10-30):
# a focused session sent two briefs and waited for the answers; both started the
# intercom session, which took them, and the session that asked was refused its
# own answers. So `send` writes the harness's id of this conversation into the
# envelope (`from-session:`), and a letter that continues it back to its sender
# carries that id (`for-session:`).
#
# The id, not the session's name: the transcript lies under it, a restart keeps
# it (measured 2026-11-01: 4 of 12 live sessions run on a transcript older than
# their process), and a new conversation in the same process gets another —
# rightly, as it has none of the letter's context. The holder is derived, never
# written, as for a topic: the session goes, and the letter is ordinary again.
# ---------------------------------------------------------------------------

# _intercom_sid_row <sessionId> — "name<US>status<US>updated" of a session live
# on this machine under that id, or nothing. Live as a mark's holder is: the pid
# answers, and the socket it names, if it names one, exists.
_intercom_sid_row() {
  local f pid name status sock upd
  command -v jq >/dev/null 2>&1 || return 0
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    grep -qF "\"$1\"" "$f" 2>/dev/null || continue
    IFS=$'\037' read -r pid name status sock upd < <(
      jq -r --arg s "$1" 'select(.sessionId == $s)
        | [(.pid // "" | tostring), (.name // ""), (.status // ""), (.messagingSocketPath // ""),
           ((.statusUpdatedAt // .updatedAt // "") | tostring)] | join("\u001f")' "$f" 2>/dev/null
    ) || continue
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    kill -0 "$pid" 2>/dev/null || continue
    [ -z "$sock" ] || [ -S "$sock" ] || continue
    printf '%s\037%s\037%s\n' "$name" "${status:-?}" "$upd"
    return 0
  done
  return 0
}

# intercom_session_state <sessionId> — where the session of that id is now:
#   self                                    this session
#   live<US><name><US><status><US><updated>   live on this machine
#   away<US><machine><US><minutes ago>      its transcript was started on another
#                                           machine and written inside the presence
#                                           window; whether it is still open nobody
#                                           here can say (see "Where a session runs")
#   gone                                    none of those
# A conversation open on both machines shares one id: live here wins.
intercom_session_state() {
  local sid="$1" row tf mm m mode ts e mins
  # The id comes from a letter, and it names files below: only what an id looks like.
  case "$sid" in ''|*[!A-Za-z0-9_-]*) printf 'gone'; return 0 ;; esac
  if [ "$sid" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then printf 'self'; return 0; fi
  row="$(_intercom_sid_row "$sid")"
  if [ -n "$row" ]; then printf 'live\037%s' "$row"; return 0; fi
  for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$sid".jsonl; do
    [ -f "$tf" ] || continue
    mm="$(_intercom_transcript_machine "$tf")"
    IFS=$'\037' read -r m mode <<<"$mm"
    [ -n "$m" ] && [ "$m" != "$(_intercom_machine_name)" ] || continue
    ts="$(tail -n 30 "$tf" 2>/dev/null | grep -o '"timestamp":"[^"]*"' | tail -1 | sed 's/^"timestamp":"//; s/"$//')"
    ts="${ts%%.*}"; ts="${ts%Z}Z"
    e="$(_intercom_epoch_utc "$ts")"
    [ -n "$e" ] || continue
    mins=$(( ($(_intercom_now) - e) / 60 )); [ "$mins" -ge 0 ] || mins=0
    [ "$mins" -le $((INTERCOM_PRESENCE_WINDOW_H * 60)) ] || continue
    printf 'away\037%s\037%s' "$m" "$mins"
    return 0
  done
  printf 'gone'
}

# _intercom_owners_at <physical dir> <owners> — every agent registered on the longest
# path around that directory (_intercom_owner_of names one of them).
_intercom_owners_at() {
  printf '%s\n' "$2" | _IC_DIR="$1/" awk -F '\t' '
    $1 != "" && index(ENVIRON["_IC_DIR"], $1 "/") == 1 {
      if (length($1) > best) { best = length($1); n = 0 }
      if (length($1) == best) who[++n] = $2
    }
    END { for (i = 1; i <= n; i++) print who[i] }'
}

# _intercom_dir_own <dir> — "<source><US><identity><US><main checkout>" as the folder
# itself says it: the last one is where a worktree hangs. A git hook's GIT_DIR would
# answer for every folder alike.
_intercom_dir_own() {
  local g
  unset GIT_DIR GIT_WORK_TREE
  cd "$1" 2>/dev/null || return 0
  g="$(git rev-parse --git-common-dir 2>/dev/null)"
  [ -z "$g" ] || g="$(_intercom_realpath "$g")"
  printf '%s\037%s\037%s\n' "$(intercom_identity_source)" "$(intercom_identity)" "${g%/.git}"
}

# _intercom_dir_agent <dir> <identity> <owners> — whose directory that is: <identity>
# as soon as anything says so, else another REGISTERED agent, else nothing (not known).
# One project has several paths — a folder moved away, the other machine's, a
# sub-directory, a worktree — so the registry, the folder's own identity and the
# checkout a worktree hangs on are all asked. What does not name a registered agent is
# "not known", never "another project" (crystal intercom-send-for-session, DL #3).
_intercom_dir_agent() {
  local dir="$1" id="$2" real whos src own main res
  real="$(_intercom_realpath "$dir")"
  whos="$(_intercom_owners_at "$real" "$3")"
  if grep -qxF -e "$id" <<<"$whos"; then printf '%s' "$id"; return 0; fi
  if [ ! -d "$dir" ]; then
    # Not here to be asked: only a path registered as it stands says whose it was. A
    # wider one around it may have held several projects since.
    printf '%s\n' "$3" | _IC_DIR="$real" awk -F '\t' '$1 == ENVIRON["_IC_DIR"] { printf "%s", $2; exit }'
    return 0
  fi
  IFS=$'\037' read -r src own main <<<"$(_intercom_dir_own "$dir")"
  case "$src" in
    config|remote|git-toplevel)
      if [ "$own" = "$id" ]; then printf '%s' "$id"; return 0; fi
      if [ -n "$main" ] && grep -qxF -e "$id" <<<"$(_intercom_owners_at "$main" "$3")"; then
        printf '%s' "$id"; return 0
      fi
      if res="$(intercom_resolve_target "$own")"; then printf '%s' "$res"; fi ;;
    *) printf '%s\n' "$whos" | sed -n 1p ;;
  esac
}

# intercom_session_agent <sessionId> <identity> — is that session one of <identity>'s:
#   yes
#   no<US><other identity>   known to be another project's
#   unknown                  the session is here, its project cannot be told
#   absent                   no transcript and no session file of it on this machine
# Read from the directories it ran in: the harness's session file, then every `cwd` of
# its transcript, in order. One that is <identity>'s settles it; "no" takes the first one
# being known as another's. A wrong "no" costs the sender the letter, a missed one a
# letter that lies until that session closes — so every doubt is "unknown".
intercom_session_agent() {
  local sid="$1" id="$2" base="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" f dirs="" found="" owners cwd who first="" n=0
  for f in "$base/sessions"/*.json; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *.sync-conflict-*) continue ;; esac
    grep -qF "\"$sid\"" "$f" 2>/dev/null || continue
    cwd="$(jq -r --arg s "$sid" 'select(.sessionId == $s) | .cwd // ""' "$f" 2>/dev/null)"
    [ -n "$cwd" ] || continue
    found=1; dirs="$dirs$cwd"$'\n'
  done
  for f in "$base/projects"/*/"$sid".jsonl; do
    [ -f "$f" ] || continue
    found=1
    dirs="$dirs$(grep -o '"cwd":"[^"]*"' "$f" 2>/dev/null | awk '!s[$0]++' | sed 's/^"cwd":"//; s/"$//')"$'\n'
  done
  [ -n "$found" ] || { printf 'absent'; return 0; }
  owners="$(_intercom_owners)"
  while IFS= read -r cwd; do
    [ -n "$cwd" ] || continue
    n=$((n + 1))
    who="$(_intercom_dir_agent "$cwd" "$id" "$owners")"
    [ "$who" != "$id" ] || { printf 'yes'; return 0; }
    [ "$n" -gt 1 ] || first="$who"
  done <<<"$dirs"
  if [ -n "$first" ]; then printf 'no\037%s' "$first"; else printf 'unknown'; fi
}

# intercom_is_answer <letter> — the letter answers one its recipient wrote. A letter
# for a session (`for-session`) may also be the sender's own word to it, or continue
# the sender's own letter: `send --for-session`, `send --reply-to` on one's own
# (crystal intercom-send-for-session, DL #4). A link that no longer resolves counts
# as an answer, as every such letter was one before.
intercom_is_answer() {
  local ref prev
  ref="$(intercom_fm_field "$1" reply-to)"
  [ -n "$ref" ] || return 1
  prev="$(intercom_find_letter "$ref" | sed -n 1p)"
  [ -n "$prev" ] || return 0
  [ "$(intercom_fm_field "$prev" from)" = "$(intercom_fm_field "$1" to)" ]
}

# intercom_letter_for <letter> — the state of the session a letter is for;
# nothing when it is for none.
intercom_letter_for() {
  local sid
  sid="$(intercom_fm_field "$1" for-session)"
  [ -n "$sid" ] || return 0
  intercom_session_state "$sid"
}

# ---------------------------------------------------------------------------
# The open set (docs/tasks/intercom-work-list-and-deferral, DL #2). One answer to
# "what in this inbox is for the asking session to take now", read by `close`
# (which may not end while one is open), by `check` in an intercom session (its
# work list) and by `open-set` (the alarm of the access layer, which wakes an
# intercom session only for these). Three places that each kept their own copy
# would part, and the alarm would wake a session for letters `close` lets it
# leave. Measured 2026-12-01 on both machines: 119 intercom sessions since 11-28
# were listed 1442 letters by `check` and took up about 269.
# ---------------------------------------------------------------------------

# intercom_letter_kind <letter> <inbox identity> — one word, in the order `close`
# has always asked:
#   residue   closed already: the same letter lies in `_done/`, and sync brought this
#             file back (intercom-take-race, DL #2); `pickup` clears it
#   copy      Syncthing's second file of a letter listed beside it
#   mine      taken by this session
#   left      taken by a session of this machine that is gone, or by an old mark
#             nobody can check: it waits for the owner
#   taken     taken by a session live here, or open on the other machine
#   step      released for a step of the owner's (`for the user:`): waits for them
#   deferred  released with a note: waits for something outside the inbox
#   scheduled for a time not come yet (`wake-at:`); once it has come the letter
#             is urgent, a note to the project itself included (DL #10)
#   elsewhere its time has come, and it names another machine (`wake-on:`): that
#             one's until `standby-at:`, urgent here from then (DL #11)
#   answer    the answer to a letter of a session still there (`for-session`)
#   topic     on the topic of a focused session, live here or active on another machine
#   withdrawn a question or a step for the owner its project took back
#             (intercom-ask-route-and-withdraw, DL #10): a letter there names it
#   note      a note the project left itself; one a program wrote there is no note (DL #12),
#             nor is a question for the owner, their word on it, or its withdrawal
#   urgent    open, and its sender's work waits on it (`waits:`)
#   open      open
intercom_letter_kind() {
  local f="$1" id="$2" v now
  [ -z "$(intercom_done_copy "$f")" ] || { printf 'residue'; return 0; }
  case "${f##*/}" in *.sync-conflict-*)
    v="${f%/*}/$(_intercom_letter_base "$f").md"
    if [ -f "$v" ] && intercom_same_letter "$f" "$v"; then printf 'copy'; return 0; fi ;;
  esac
  v="$(intercom_letter_mark "$f")"
  if [ -n "$v" ]; then
    case "$(intercom_mark_state "$v")" in
      self)        printf 'mine' ;;
      gone|unsure) printf 'left' ;;
      *)           printf 'taken' ;;
    esac
    return 0
  fi
  v="$(intercom_fm_field "$f" deferred)"
  if [ -n "$v" ]; then
    case "${v#* }" in "for the user:"*) printf 'step' ;; *) printf 'deferred' ;; esac
    return 0
  fi
  v="$(intercom_fm_field "$f" wake-at)"
  if [ -n "$v" ]; then
    now="$(_intercom_iso_utc "$(_intercom_now)")"
    if intercom_not_yet "$v" "$now"; then printf 'scheduled'; return 0; fi
    intercom_wake_here "$v" "$(intercom_fm_field "$f" wake-on)" "$(intercom_fm_field "$f" standby-at)"
    if intercom_not_yet "$_IC_WAKE_HERE" "$now"; then printf 'elsewhere'; else printf 'urgent'; fi
    return 0
  fi
  case "$(intercom_letter_for "$f")" in live*|away*) printf 'answer'; return 0 ;; esac
  v="$(intercom_letter_topic "$f")"
  case "${v%%$'\037'*}" in held|away) printf 'topic'; return 0 ;; esac
  if [ -n "$(intercom_fm_field "$f" ask)" ]; then
    ! intercom_withdrawn "$f" >/dev/null || { printf 'withdrawn'; return 0; }
  elif [ "$(intercom_fm_field "$f" from)" = "$id" ] && ! intercom_program_letter "$f" \
       && [ -z "$(intercom_fm_field "$f" owner-word)" ] && ! intercom_withdraws "$f" >/dev/null; then
    printf 'note'; return 0
  fi
  if [ -n "$(intercom_fm_field "$f" waits)" ]; then printf 'urgent'; else printf 'open'; fi
}

# intercom_inbox_kinds <identity> — "<kind><TAB><created><TAB><file>" for every
# letter of that inbox, the open ones first: urgent, then open, each oldest
# first; the rest after them in inbox order.
intercom_inbox_kinds() {
  local f k
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    k="$(intercom_letter_kind "$f" "$1")"
    printf '%s\t%s\t%s\n' "$k" "$(intercom_fm_field "$f" created)" "$f"
  done < <(intercom_inbox_list "$1") | awk -F '\t' '
    { r = ($1 == "urgent") ? 0 : (($1 == "open") ? 1 : 2) }
    r < 2 { print r "\t" $2 "\t" NR "\t" $0; next }
    { print r "\t\t" NR "\t" $0 }' | sort -t "$(printf '\t')" -k1,1n -k2,2 -k3,3n | cut -f4-
}

# intercom_kind_label <kind> <n> — how the count line of `check` names n letters
# of a kind it does not list.
intercom_kind_label() {
  case "$1" in
    residue)  printf '%s closed already (copies sync brought back)' "$2" ;;
    copy)     printf '%s second files of a letter counted already' "$2" ;;
    mine)     printf '%s taken by this session' "$2" ;;
    left)     printf '%s taken by a session that is gone (left for the user)' "$2" ;;
    taken)    printf '%s taken by another session' "$2" ;;
    step)     printf '%s waiting on a step of the user'"'"'s' "$2" ;;
    deferred) printf '%s released with a note (waiting for something outside the inbox)' "$2" ;;
    answer)   printf '%s answers to a session still there' "$2" ;;
    topic)    printf '%s on the topic of a focused session' "$2" ;;
    scheduled) printf '%s for a time not come yet (wake-at)' "$2" ;;
    elsewhere) printf '%s for another machine (wake-on)' "$2" ;;
    withdrawn) printf '%s questions for the user taken back by who asked (not to be put)' "$2" ;;
    note)     printf '%s notes this project left itself' "$2" ;;
  esac
}

# ---------------------------------------------------------------------------
# A question for the owner, through the session that wrote the letter
# (docs/tasks/intercom-hitl-via-initiator, DL #5). The owner, 2026-10-28: an
# intercom session mostly handles what needs them, and nothing stops it asking
# through the session that started the exchange, where they have just been;
# a line on their list at HQ reaches them hours later.
#
# The answer is checked where it is written and again where it is read: a word
# retold is an agent's claim. What counts is what the access layer's own check
# counts, or a word taken here would be refused there: a turn the human typed
# (`turnOrigin: human`), or typed in the middle of a turn (a `queued_command`
# from `human`). A choice in a question dialog carries no `turnOrigin` (134 such
# records in 400 transcripts, 2026-11-01), a `!` command is not a word, and
# another session's message comes from `peer`.
#
# The mark alone does not make a turn typed: the summary a compaction writes has
# it too (40 of 6993 records in 600 transcripts, 2026-11-01), and that text is the
# model's. So is `isMeta`, and `isSidechain` is not this conversation: the same
# three retro-corpus.py leaves out. A security review caught it in 2.71.0.
#
# All this catches mistakes and a word retold. Letters and transcripts are plain
# files of one user, so it does not stop an agent set on forging both.
# ---------------------------------------------------------------------------

# _intercom_human_turns <transcript> [<after>] — the turns the human typed there,
# one per line, whitespace collapsed; with <after> (a `created:` time) only those
# later than it. A line that is not JSON yet (being written) is skipped. The first
# command decides nothing: it spares jq the rest of a long transcript.
_intercom_human_turns() {
  { _intercom_transcript_line human "$1" || grep -F '"human"' "$1" 2>/dev/null; } | jq -Rr --arg after "${2:-}" '
    def text: if type == "string" then .
              elif type == "array" then (map(select(type == "object" and .type == "text") | .text // "") | join(" "))
              else "" end;
    (fromjson? // {}) |
    select((.isCompactSummary | not) and (.isMeta | not) and (.isSidechain | not)) |
    select($after == "" or (((.attachment.timestamp? // .timestamp) // "") > $after)) |
    (if .type == "user" and .turnOrigin == "human" then (.message.content | text)
     elif .type == "attachment" and .attachment.type == "queued_command"
          and .attachment.origin.kind == "human" and ((.attachment.commandMode // "prompt") == "prompt")
       then (.attachment.prompt | text)
     else "" end)
    | select(test("^\\s*<(bash-|command-|local-command)") | not)
    | gsub("\\s+"; " ")' 2>/dev/null
}

# _intercom_has_word <word> — stdin holds a line where <word> stands with no
# letter or digit against either end: «да» is not found in «когда». The regex is
# jq's, as awk and grep here count bytes. An error finds nothing.
_intercom_has_word() {
  jq -Rne --arg w "$1" '
    ($w | gsub("(?<c>[\\\\.^$|?*+()\\[\\]{}])"; "\\\(.c)")) as $re
    | any(inputs; test("(^|[^\\p{L}\\p{N}_])" + $re + "($|[^\\p{L}\\p{N}_])"))' >/dev/null 2>&1
}

# intercom_word_said <sessionId> <word> [<after>] — 0: the word stands in a turn
# the human typed in that session, later than <after> when given; 1: it does not;
# 2: no transcript of it here. Exact after one cleaning, so nothing retold passes;
# the access layer's own minimum length is its own (DL #5).
intercom_word_said() {
  local word tf found=2
  case "$1" in ''|*[!A-Za-z0-9_-]*) return 2 ;; esac
  word="$(_intercom_topic_clean "$2")"
  # A run with no letter or digit is nobody's word: « — » stands in most messages.
  printf '%s' "$word" | jq -Rse 'test("[\\p{L}\\p{N}]")' >/dev/null 2>&1 || return 1
  for tf in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"/*/"$1".jsonl; do
    [ -f "$tf" ] || continue
    found=1
    _intercom_human_turns "$tf" "${3:-}" | _intercom_has_word "$word" && return 0
  done
  return "$found"
}

# intercom_questions_here <identity> <sessionId> [<kind>] — the questions for the
# owner in that inbox this session is the one to put, one path per line: addressed
# to it, or, in a session that is not focused, addressed to a session that is gone.
# <kind> is the value of `ask:`: `owner` (default) a question, `step` a step
# (intercom-owner-step-and-own-arrival, Sidetrack #1).
intercom_questions_here() {
  local f fs
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    fs="$(intercom_fm_field "$f" for-session)"
    if [ -z "$fs" ] || [ "$fs" != "$2" ]; then
      ! intercom_focused || continue
      [ "$(intercom_session_state "$fs")" = gone ] || continue
    fi
    intercom_withdrawn "$f" >/dev/null || printf '%s\n' "$f"
  done < <(_intercom_letters_where "$1" ask "${3:-owner}")
}

# ---------------------------------------------------------------------------
# What became of a question for the owner (intercom-ask-route-and-withdraw, DL #10, #11).
# Read from the letters themselves: one that `withdraws:` it, one that answers it, the
# `forwarded:` mark in it. Nothing is stored beside them.
# ---------------------------------------------------------------------------

# intercom_withdrawn <question letter> — the letter by which its own project took it back,
# in the same inbox or archive; fails when there is none. Anyone else's names nothing.
intercom_withdrawn() {
  local ref from f
  ref="$(intercom_letter_ref "$1")"; from="$(intercom_fm_field "$1" from)"
  [ -n "$ref" ] && [ -n "$from" ] || return 1
  while IFS= read -r f; do
    [ "$(intercom_fm_field "$f" withdraws)" = "$ref" ] && [ "$(intercom_fm_field "$f" from)" = "$from" ] || continue
    printf '%s' "$f"; return 0
  done < <(_intercom_naming "$(intercom_inbox_dir "${ref%%/*}")" "withdraws: $ref")
  return 1
}

# intercom_withdraws <letter> — the question that letter takes back, the same pair read from
# its other end: in one inbox or archive, a question or a step for the owner, asked by the
# project that wrote the letter. `withdraws:` alone is a claim any letter can make
# (security review of vdm 2.133.0), so nobody reads the field without this.
intercom_withdraws() {
  local ref own dir f
  ref="$(intercom_fm_field "$1" withdraws)"; own="$(intercom_letter_ref "$1")"
  [ -n "$ref" ] && [ -n "$own" ] && [ "${ref%%/*}" = "${own%%/*}" ] && intercom_plain_name "${ref#*/}" || return 1
  dir="$(intercom_inbox_dir "${own%%/*}")"
  for f in "$dir/${ref#*/}.md" "$dir/_done/${ref#*/}.md"; do
    [ -f "$f" ] && [ -n "$(intercom_fm_field "$f" ask)" ] || continue
    [ "$(intercom_fm_field "$f" from)" = "$(intercom_fm_field "$1" from)" ] || continue
    printf '%s' "$f"; return 0
  done
  return 1
}

# intercom_answered <question letter> — the letter that answers it: the owner's word, else
# any other its recipient wrote on it. A project that asked in its own HQ session has only
# the first: what else it writes on its own question answers nothing.
intercom_answered() {
  local ref to from f any=""
  ref="$(intercom_letter_ref "$1")"; to="${ref%%/*}"; from="$(intercom_fm_field "$1" from)"
  [ -n "$ref" ] && [ -n "$from" ] || return 1
  while IFS= read -r f; do
    [ "$(intercom_fm_field "$f" reply-to)" = "$ref" ] && [ "$(intercom_fm_field "$f" from)" = "$to" ] || continue
    [ -z "$(intercom_fm_field "$f" ask)$(intercom_fm_field "$f" withdraws)" ] || continue
    if [ -n "$(intercom_fm_field "$f" owner-word)" ]; then printf '%s' "$f"; return 0; fi
    [ "$from" = "$to" ] || any="${any:-$f}"
  done < <(_intercom_naming "$(intercom_inbox_dir "$from")" "reply-to: $ref")
  [ -n "$any" ] && printf '%s' "$any"
}

# _intercom_fm_put <letter> <key> <value> [append] — write one envelope key:
# every earlier line of that key dropped, then the new one written when the
# value is not empty. With `append` the earlier lines stay: a miss is a record,
# and a letter may be missed twice.
_intercom_fm_put() {
  local f="$1" key="$2" value="$3" mode="${4:-}" tmp
  [ -f "$f" ] || return 1
  tmp="$(_intercom_mktemp 2>/dev/null)" || return 1
  # The value through the environment: `-v` would turn a backslash in a topic
  # into an escape sequence.
  _IC_FM_VALUE="$value" awk -v key="$key" -v append="$mode" '
    BEGIN { value = ENVIRON["_IC_FM_VALUE"] }
    NR == 1 && $0 == "---" { infm = 1; print; next }
    infm && $0 == "---"    { if (value != "") print key ": " value; infm = 0; print; next }
    infm && append == "" && index($0, key ":") == 1 { next }
    { print }
  ' "$f" > "$tmp" 2>/dev/null && head -1 "$tmp" | grep -q '^---$' \
    && cat "$tmp" > "$f" && rm -f "$tmp" && {
      # A letter rewritten in place leaves its folder's time as it was, and that
      # time is what the mid-turn hook reads: a topic named afterwards is news.
      touch "${f%/*}" 2>/dev/null
      return 0
    }
  rm -f "$tmp"
  return 1
}

# ---------------------------------------------------------------------------
# What continues a letter (docs/tasks/intercom-continuation-seen). `chain` walks
# `reply-to:` back; nothing walked it forward, so a brief and its correction, or a
# brief and this project's own `ask` on it, were worked by two sessions that did not
# know of each other (field case 2026-11-17: two drafts of one letter, the cancelled
# one on the owner's sheet). Derived from the envelopes, stored nowhere.
# ---------------------------------------------------------------------------

# intercom_continuations <identity> <slug> <sender> — a row per letter whose
# `reply-to:` is <identity>/<slug>:
#   "in<US><slug><US><from><US><taken mark><US>"          in this project's inbox or archive
#   "out<US><slug><US><to><US><US><from-session>"   this project's own, in the sender's,
#                                                 or its question to its own HQ session
# Only the sender's folder is read for the second kind: an answer, a question or an
# outcome on a letter goes there.
intercom_continuations() {
  local id="$1" slug="$2" sender="$3" ref="$1/$2" d f
  while IFS= read -r f; do
    [ "$(intercom_fm_field "$f" reply-to)" = "$ref" ] || continue
    ! intercom_leftover "$f" || continue
    if [ "$(intercom_fm_field "$f" from)" = "$id" ] && [ -n "$(intercom_fm_field "$f" ask)" ]; then
      printf 'out\037%s\037%s\037\037%s\n' "$(basename "$f" .md)" "$id" "$(intercom_fm_field "$f" from-session)"
      continue
    fi
    printf 'in\037%s\037%s\037%s\037\n' "$(basename "$f" .md)" "$(intercom_fm_field "$f" from)" "$(intercom_fm_field "$f" taken)"
  done < <(_intercom_naming "$(intercom_inbox_dir "$id")" "reply-to: $ref")
  [ -n "$sender" ] && [ "$sender" != "$id" ] || return 0
  case "$sender" in */*|.*) return 0 ;; esac
  while IFS= read -r f; do
    [ "$(intercom_fm_field "$f" reply-to)" = "$ref" ] && [ "$(intercom_fm_field "$f" from)" = "$id" ] || continue
    printf 'out\037%s\037%s\037\037%s\n' "$(basename "$f" .md)" "$sender" "$(intercom_fm_field "$f" from-session)"
  done < <(_intercom_naming "$(intercom_inbox_dir "$sender")" "reply-to: $ref")
}

# _intercom_naming <inbox dir> <line> — the letters there, archive included, that
# hold that whole line.
_intercom_naming() {
  [ -d "$1" ] || return 0
  find "$1" -maxdepth 2 -name '*.md' ! -name '*.sync-conflict-*' -exec grep -lxF -- "$2" {} + 2>/dev/null
}

# ---------------------------------------------------------------------------
# Balls held from picked-up letters (docs/tasks/held-ball-after-pickup, DL #2).
# An outcome often leaves the ball with its recipient: `- [ ] <recipient> — <what>
# ⏰ <date>`. `pickup` moves the letter to `_done/`, and the next session knows of
# the ball only if it was written where the project keeps its open items. Field
# case (HQ, 2026-10-27): of 19 picked-up letters with the ball on the HQ, two had
# no item at home; an answer the executor needed for its next step reached it only
# when the owner asked. The pair is already on disk — the letter and the home —
# so nothing is recorded: a ball is named while no line of the home mentions it,
# and stops being named once one does, open or closed.
# ---------------------------------------------------------------------------
# VDM_INTERCOM_HELD_DAYS narrows it for tests: a file's ctime cannot be set back.
INTERCOM_HELD_BALL_DAYS="${VDM_INTERCOM_HELD_DAYS:-14}"

# What stands before and after a letter's name where a text names it: a name is whole, not
# part of a longer one. Its path is its name too — `<project>/_done/<slug>.md` — and so is a
# name with the full stop of its sentence; `<slug>.1793580599.md`, `<slug>-outcome.md` and
# the a.b of a.b.c are other names (letter-named-by-path). One rule for awk and for grep.
_IC_NAME_HEAD='(^|[^A-Za-z0-9._-])'
_IC_NAME_TAIL='([.]md)?[.]?([^A-Za-z0-9._-]|$)'

# For awk: ball_what(item) — what stands after "<who> — "; nothing(what) — that asks
# nobody for anything, so it is no ball: "ничего", "ничего от вас", "nothing open on this
# brief", "ничего; пункт закрыт". One predicate for every reader of balls
# (printf-pipe-write-error, DL #4). Closed forms only, matched whole: a word more and it
# may be work — "ничего не трогать до 05.01", "ничего, пока нет бланка", "ничего; снять
# ключ" stay balls, for a reminder too many costs less than a promise lost.
_IC_AWK_NOTHING='
    function ball_what(s,   k) {
      if ((k = index(s, " \342\200\224 ")) || (k = index(s, " \342\200\223 "))) return substr(s, k + 5)
      return (k = index(s, " - ")) ? substr(s, k + 3) : ""
    }
    function nothing(w,   n, t, c) {
      sub(/[ \t]*\342\217\260.*$/, "", w); gsub(/[*_`"]|«|»/, "", w)
      gsub(/^[ \t]+|[ \t.;,]+$/, "", w)
      if (!match(w, /^((Б|б)ольше +)?((Н|н)ичего|[Nn]othing)/)) return 0
      w = substr(w, RLENGTH + 1)
      # A closing clause: "; пункт закрыт", ", моя часть закрыта".
      if (match(w, /[,;:.] +[^,;:.]*$/)) {
        c = substr(w, RSTART + 1)
        if (c ~ /^( +[^ ]+)?( +[^ ]+)?( +[^ ]+)?( +[^ ]+)? +(закрыт|закрыто|закрыта|закрываю|closed|done)$/ && c !~ / (не|пока|если|когда|not|until|if|when) /) w = substr(w, 1, RSTART - 1)
      }
      sub(/^ +(не +(нужно|требуется|надо|жду|ждём|ждем|ждёт|ждет)|open|owed|left|needed|more|else)/, "", w)
      if (w == "") return 1
      # Whom or what it concerns, in up to three words, none of them a verb to do.
      return w ~ /^ +(от|по|for|from|on|to) +[^ ,;:.]+( +[^ ,;:.]+)?( +[^ ,;:.]+)?$/ && (w " ") !~ /( (не|not) |ть )/
    }
'

# _intercom_named_in <slug> <list file> — those of the listed letters that name <slug>.
_intercom_named_in() {
  local re
  re="${_IC_NAME_HEAD}$(printf '%s' "$1" | sed 's/\./\\./g')${_IC_NAME_TAIL}"
  tr '\n' '\0' < "$2" | LC_ALL=C xargs -0 grep -lE -- "$re" 2>/dev/null
}

# intercom_outcome_sent <me> <sender> <slug> [<mine>] — a letter from <me> that
# names <slug> lies in <sender>'s inbox or archive: the brief's outcome went back.
# <mine> is a file listing <me>'s letters there, one path per line, when the
# caller asks for many slugs of one sender (see _intercom_mine_in).
intercom_outcome_sent() {
  local me="$1" sender="$2" slug="$3" mine="${4:-}"
  if [ -z "$mine" ]; then
    mine="$(_intercom_mktemp 2>/dev/null)" || return 1
    _intercom_mine_in "$me" "$sender" > "$mine"
    [ -n "$(_intercom_named_in "$slug" "$mine")" ]
    local rc=$?
    rm -f "$mine"
    return "$rc"
  fi
  [ -n "$(_intercom_named_in "$slug" "$mine")" ]
}

# _intercom_answers <slug> <created> <mine> <names> — what answers the outcome <slug> among
# <mine>: a line "closed" and nothing after it when a letter there closes the balls it
# left, else the answers that leave a ball here themselves, one path per line: each
# closes it once the home holds its own ball. More is asked than of a brief's outcome:
# naming the slug is not enough (the store, 2026-12-25: 145 balls of outcomes named by a
# letter back). Three were named by a letter written BEFORE them, a request that gave its
# answer a slug in advance; one by a step for the user (`ask:`); 25 by an answer that
# leaves a ball here itself, written nowhere at home
# (ball-answered-on-outcome-letter, DL #3).
_intercom_answers() {
  local since="$2" names="$4" f at
  while IFS= read -r f; do
    [ -z "$(intercom_fm_field "$f" ask)" ] || continue
    at="$(intercom_fm_field "$f" created)"
    if [ -n "$since" ] && [ -n "$at" ] && [[ "$at" < "$since" ]]; then continue; fi
    if [ -z "$(_intercom_own_items "$names" "$f")" ]; then echo closed; return 0; fi
    printf '%s\n' "$f"
  done < <(_intercom_named_in "$1" "$3")
}

# _intercom_mine_in <me> <sender> — the letters from <me> in <sender>'s inbox and
# archive, one path per line. One grep over that store, however many slugs follow.
_intercom_mine_in() {
  local dir
  dir="$(intercom_inbox_dir "$2")"
  [ -d "$dir" ] || return 0
  grep -lxF -- "from: $1" "$dir"/*.md "$dir"/_done/*.md 2>/dev/null
}

# _intercom_home_lines — the text a ball may be written in: every crystal here,
# whatever its status (a ball done and ticked is not owed again), whole — its
# References name the letters it holds — and every file `comms.pending-paths`
# declares.
_intercom_home_lines() {
  local lib="$_INTERCOM_LIB_DIR/../lib/crystal-path.sh" top cfg
  if [ -f "$lib" ]; then
    ( . "$lib" 2>/dev/null || exit 0
      find_workitems 2>/dev/null | tr '\n' '\0' | xargs -0 cat 2>/dev/null )
  fi
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
  if [ -d "$top/.claude" ]; then cfg="$top/.claude/vdm-plugins.json"; else cfg="$top/.qwen/vdm-plugins.json"; fi
  [ -f "$cfg" ] && command -v jq >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 || return 0
  jq -r '(.comms["pending-paths"] // [])[]' "$cfg" 2>/dev/null \
    | python3 -I -c 'import glob, os, sys
top = sys.argv[1]
for g in sys.stdin.read().split("\n"):
    if g:
        for f in sorted(glob.glob(os.path.join(top, g), recursive=True)):
            if os.path.isfile(f):
                try: sys.stdout.write(open(f, encoding="utf-8", errors="replace").read() + "\n")
                except OSError: pass' "$top" 2>/dev/null
}

# _intercom_my_names <identity> — every name the directory knows that agent by,
# folded, one per line: an item's <who> may be any of them.
_intercom_my_names() {
  printf '%s\n' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]'
  intercom_registry_get "$1" "$_INTERCOM_JQ_FOLD"' [(.names // [])[], (.aliases // [])[]] | .[] | fold'
}

# _intercom_own_items <names> <letter>… — one awk pass over the letters:
# "<file>\t<from>\t<reply-to>\t<slug>\t<what>" for every open item whose <who> folds
# into one of <names>, in letters whose envelope does not say where their balls
# live (`ball-home:`). The fold is the directory's own: ASCII lower case, runs of
# blanks and underscores to one dash, no edge dashes. An item reads
# "<who> — <what>" (an en dash or a hyphen between spaces also does).
# An item whose <what> is "nothing" is not one (_IC_AWK_NOTHING).
_intercom_own_items() {
  local names="$1"; shift
  [ $# -gt 0 ] || return 0
  _IC_NAMES="$names" LC_ALL=C awk "$_IC_AWK_NOTHING"'
    function fold(s) { s = tolower(s); gsub(/[ \t_]+/, "-", s); sub(/^-+/, "", s); sub(/-+$/, "", s); return s }
    function strip(v) { gsub(/^[ \t]+|[ \t]+$/, "", v); gsub(/^"|"$/, "", v); return v }
    BEGIN {
      n = split(ENVIRON["_IC_NAMES"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") mine[a[i]] = 1
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; from = ""; rto = ""; slug = ""; home = 0; infm = 0; first = 1; c = 0
        while ((getline line < f) > 0) {
          if (first) { first = 0; if (line == "---") { infm = 1; continue } }
          if (infm) {
            if (line == "---") { infm = 0; continue }
            if (line ~ /^from:/) from = strip(substr(line, 6))
            if (line ~ /^reply-to:/) rto = strip(substr(line, 10))
            if (line ~ /^slug:/) slug = strip(substr(line, 6))
            if (line ~ /^ball-home:/) home = 1
            continue
          }
          if (line !~ /^- \[ \] /) continue
          item = substr(line, 7)
          if ((k = index(item, " \342\200\224 ")) || (k = index(item, " \342\200\223 "))) { who = substr(item, 1, k - 1); what = substr(item, k + 5) }
          else if (k = index(item, " - ")) { who = substr(item, 1, k - 1); what = substr(item, k + 3) }
          else continue
          if ((fold(who) in mine) && !nothing(what)) { c++; w[c] = what }
        }
        close(f)
        if (slug == "") { slug = f; sub(/^.*\//, "", slug); sub(/\.md$/, "", slug) }
        if (!home) for (j = 1; j <= c; j++) printf "%s\t%s\t%s\t%s\t%s\n", f, from, (rto == "" ? "-" : rto), slug, w[j]
        delete w
      }
      exit
    }' "$@"
}

# word(s, w) for awk: the text names the letter w (_IC_NAME_HEAD, _IC_NAME_TAIL).
_IC_AWK_WORD='
    function word(s, w,   p, off, b, a) {
      off = 0
      while ((p = index(substr(s, off + 1), w)) > 0) {
        p += off
        b = (p == 1) ? "" : substr(s, p - 1, 1); a = substr(s, p + length(w), 5)
        if (b ~ /^'"$_IC_NAME_HEAD"'$/ && a ~ /^'"$_IC_NAME_TAIL"'/) return 1
        off = p
      }
      return 0
    }
'

# _intercom_names_any <text> <name>… — the text names a letter by one of these names.
_intercom_names_any() {
  local text="$1" n
  shift
  for n in "$@"; do
    [ -n "$n" ] || continue
    ! printf '%s\n' "$text" | _IC_W="$n" LC_ALL=C awk "$_IC_AWK_WORD"'
      !hit && word($0, ENVIRON["_IC_W"]) { hit = 1 } END { exit !hit }' || return 0
  done
  return 1
}

# _intercom_balls_left <identity> <home file> <names> <letter>… — "<file>\t<what>"
# for every ball the agent holds in those letters that the home does not hold.
# A letter's balls are held when the home names the letter by its slug — the
# envelope's, since the file is renamed on its way: a clash in the archive stamps it,
# sync suffixes it (letter-back-after-archive, DL #2) — or by the file's name: a
# crystal grown from it, or one that cites it — or when the answer went back: a brief's
# outcome, or an answer to an outcome (_intercom_answers). Measured on this
# repository's archive 2026-11-01, text alone named twelve balls, nearly all of
# briefs long closed by outcomes or held by crystals in their own words. Otherwise an item counts as held when the home has its text;
# the date after ⏰ is not matched, so an item rewritten with another date counts.
# The dear checks run only for a letter with a ball left.
_intercom_balls_left() {
  local id="$1" home="$2" names="$3"; shift 3
  local f from rto what slug name cur="" curfrom="" currto="" curslug="" left="" cache mine k=0
  cache="$(_intercom_mktemp -d 2>/dev/null)" || return 0
  _ic_flush_letter() {
    local n ans all=""
    [ -n "$cur" ] && [ -n "$left" ] || return 0
    name="$(basename "$cur" .md)"
    if [ -n "$curfrom" ] && [ "$curfrom" != "$id" ]; then
      # One listing of this agent's letters per sender, however many briefs.
      mine="$cache/mine.$(printf '%s' "$curfrom" | tr -c 'A-Za-z0-9._-' '_')"
      [ -f "$mine" ] || _intercom_mine_in "$id" "$curfrom" > "$mine"
      for n in "$curslug" "$name"; do
        if [ "$currto" = "-" ]; then
          intercom_outcome_sent "$id" "$curfrom" "$n" "$mine" && return 0
        else
          ans="$(_intercom_answers "$n" "$(intercom_fm_field "$cur" created)" "$mine" "$names")"
          # A "closed" after other answers needs no case: no letter is called that, so
          # it is never among the answers still open.
          [ "$ans" != closed ] || return 0
          [ -z "$ans" ] || all="${all}${ans}"$'\n'
        fi
        [ "$name" != "$curslug" ] || break
      done
    fi
    [ -z "$all" ] || printf '%s' "$all" > "$cache/answers.$k"
    printf '%s' "$left" > "$cache/left.$k"; k=$((k + 1))
  }
  # The home is held in memory by one awk, and every item and every letter's slug
  # is looked up there: a grep over the 1.3 MB per item and per letter was most of
  # the cost (2026-11-01). A slug counts only as a whole name, not inside another.
  while IFS="$(printf '\t')" read -r f from rto slug what; do
    if [ "$f" != "$cur" ]; then _ic_flush_letter; cur="$f"; curfrom="$from"; currto="$rto"; curslug="$slug"; left=""; fi
    left="${left}${f}"$'\t'"${what}"$'\n'
  done < <(_intercom_own_items "$names" "$@" | LC_ALL=C awk -v homef="$home" "$_IC_AWK_WORD"'
    BEGIN { RS = "\001"; if ((getline home < homef) <= 0) home = ""; close(homef); RS = "\n"; FS = "\t" }
    {
      f = $1; n = split(f, parts, "/"); name = parts[n]; sub(/\.md$/, "", name)
      if (!(f in seen)) { seen[f] = 1; held[f] = word(home, $4) || word(home, name) }
      if (held[f]) next
      core = $5; sub(/[ \t]*\342\217\260.*$/, "", core); if (core == "") core = $5
      if (index(home, core)) next
      print
    }')
  _ic_flush_letter
  # The answers that leave a ball here are looked up in the home together: one more
  # reading of it, not one per answer (11 MB of crystals, 2026-12-25: 4.0 s of a start).
  # They are this agent's own letters, so no answer is sought for them in turn.
  local answers=() i
  while IFS= read -r f; do answers+=("$f"); done < <(cat "$cache"/answers.* 2>/dev/null | sort -u)
  [ ${#answers[@]} -eq 0 ] || ( _intercom_balls_left "$id" "$home" "$names" "${answers[@]}" ) | cut -f1 | sort -u > "$cache/open"
  for ((i = 0; i < k; i++)); do
    [ -f "$cache/answers.$i" ] && grep -qvxFf "$cache/open" "$cache/answers.$i" || cat "$cache/left.$i"
  done
  rm -rf "$cache"
}

# intercom_letter_balls <letter> <identity> <home file> <names> — the balls of
# one letter left to write down, as "<what>" lines (pickup, at the moment of the act).
intercom_letter_balls() {
  _intercom_balls_left "$2" "$3" "$4" "$1" | cut -f2-
}

# intercom_held_balls <identity> — "<letter ref>\t<what>" for every ball of that
# agent in a letter it picked up in the last INTERCOM_HELD_BALL_DAYS days (the
# file's ctime: the move into `_done/` sets it) that is written nowhere at home.
# The window keeps a session start from growing with the archive.
intercom_held_balls() {
  local id="$1" dir f files=() home names root
  dir="$(intercom_inbox_dir "$id")/_done"
  [ -d "$dir" ] || return 0
  while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(
    find "$dir" -maxdepth 1 -type f -name '*.md' -ctime -"$INTERCOM_HELD_BALL_DAYS" 2>/dev/null)
  [ ${#files[@]} -gt 0 ] || return 0
  # The home is read once, into a file every letter is matched against, and
  # matched by bytes (LC_ALL=C: an exact substring is the same either way): piped
  # as a string per letter it cost 13 s of 15 on this repository's archive, and
  # a UTF-8 grep per item most of the rest (1.3 MB of crystals; 2026-11-01).
  home="$(_intercom_mktemp 2>/dev/null)" || return 0
  _intercom_home_lines > "$home"
  names="$(_intercom_my_names "$id")"
  root="$(intercom_store_root)"
  _intercom_balls_left "$id" "$home" "$names" "${files[@]}" | while IFS="$(printf '\t')" read -r f what; do
    [ -n "$f" ] || continue
    f="${f#"$root"/}"; printf '%s/%s\t%s\n' "${f%%/*}" "$(basename "$f" .md)" "$what"
  done
  rm -f "$home"
}

# _intercom_today — today's date, YYYY-MM-DD (UTC). VDM_INTERCOM_TODAY pins it
# for tests, the same way the comms tools pin theirs.
_intercom_today() {
  if [ -n "${VDM_INTERCOM_TODAY:-}" ]; then printf '%s' "$VDM_INTERCOM_TODAY"; return; fi
  date -u +%Y-%m-%d
}

# intercom_sent_list <identity> — every letter that identity wrote which is
# still in someone else's inbox, oldest first:
#   "<age-days><TAB><inbox><TAB><slug><TAB><title><TAB><file><TAB><wake-at><TAB><deferred>"
#
# "Unpicked" is where the file lies, not what its `status:` says: `pickup` is the
# only thing that moves a letter into `_done/`, while the status value is
# written by different versions and different hands (`pending` and `new` both
# occur). The sender's own inbox is skipped — a note to self is already counted
# by `check`. Age is in whole calendar days, from the envelope's `created:`.
#
# <deferred> is the envelope's `deferred: <time> <note>`, empty when there is
# none: the recipient read the letter and released it with what it waits for.
# The sender's side has to see it, or a letter the recipient already handled is
# offered a wake every day it lies there — five wakes, then whole intercom
# sessions started for nothing (docs/tasks/intercom-sent-ignores-deferred, DL #1,
# #3, #7). It is the last column: empty, it vanishes under `read` without
# shifting the others.
#
# <wake-at> is the envelope's `wake-at:`, `-` when there is none (never empty, or
# `read` would collapse it into the column after): a letter for a time not come
# yet is nobody's, and offered a wake at three days old it would be raised before
# its date (crystal intercom-dated-letter-if-missed).
#
# One awk pass over every inbox: this runs at session start, and a field-per-
# process version took 0.9 s on a store of ~110 letters. The files are read with
# getline rather than as awk's input: a letter archived between the listing and
# the read is a file awk cannot open, and macOS awk stops the whole pass there —
# every letter after it dropped out of the list, which reads as picked up
# (vorobyev.name, 2026-10-23). getline only returns -1, and the letter is skipped.
intercom_sent_list() {
  local me="$1" root d f
  root="$(intercom_store_root)"
  [ -d "$root" ] || return 0
  local files=()
  for d in "$root"/*/; do
    d="${d%/}"
    case "$(basename "$d")" in _*|"$me") continue ;; esac
    for f in "$d"/*.md; do
      [ -f "$f" ] && files+=("$f")
    done
  done
  [ ${#files[@]} -gt 0 ] || return 0
  awk -v me="$me" -v today="$(_intercom_today)" '
    function days(s,   y, m, d, era, yoe, doy) {
      if (s !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) return -1
      y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0
      y -= (m <= 2)
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
      return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    }
    function strip(v) { gsub(/^[ \t]+|[ \t]+$/, "", v); gsub(/^"|"$/, "", v); return v }
    function emit(file, from, created, title, deferred, wake,   n, parts, inbox, slug, c, t, age) {
      if (from != me) return
      n = split(file, parts, "/"); inbox = parts[n - 1]; slug = parts[n]; sub(/\.md$/, "", slug)
      c = days(created); t = days(today)
      age = (c < 0 || t < 0) ? 0 : t - c
      if (age < 0) age = 0
      if (title == "") title = slug     # never empty: an empty field collapses under read
      gsub(/\t/, " ", deferred)
      if (wake == "") wake = "-"        # never empty: read collapses an empty field between tabs
      printf "%d\t%s\t%s\t%s\t%s\t%s\t%s\n", age, inbox, slug, title, file, wake, deferred
    }
    BEGIN {
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; from = ""; created = ""; title = ""; deferred = ""; wake = ""; infm = 0; first = 1
        while ((getline line < f) > 0) {
          if (first) { first = 0; infm = (line == "---"); continue }
          if (infm && line == "---") { infm = 0; continue }
          if (infm && line ~ /^from:/)     { from = strip(substr(line, 6)); continue }
          if (infm && line ~ /^created:/)  { created = strip(substr(line, 9)); continue }
          if (infm && line ~ /^deferred:/) { deferred = strip(substr(line, 10)); continue }
          if (infm && line ~ /^wake-at:/)  { wake = strip(substr(line, 9)); continue }
          if (!infm && line ~ /^# /) { title = substr(line, 3); break }
        }
        close(f)
        if (!first) emit(f, from, created, title, deferred, wake)
      }
      exit
    }
  ' "${files[@]}" | sort -t "$(printf '\t')" -k1,1nr | while IFS= read -r d; do
    # Archived there, and sync brought the file back: it was picked up, and nobody is to
    # be woken for it (letter-back-after-archive, Sidetrack #1).
    f="${d#*$'\t'}"; f="${f#*$'\t'}"; f="${f#*$'\t'}"; f="${f#*$'\t'}"
    intercom_leftover "${f%%$'\t'*}" || printf '%s\n' "$d"
  done
}
