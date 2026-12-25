#!/bin/bash
# crystal-hydrate.sh — SessionStart hook. Implements Decision Log #23 Layer 1:
# at session start, surface active crystals so the assistant can Read the
# workitem(s) for context before doing anything else.
#
# Output: JSON hookSpecificOutput with additionalContext — same shape used
# by docs-sync-reminder.sh. Silent when zero active crystals exist AND no
# non-canonical drift to flag.
#
# The text stays under the length the harness delivers whole: past it a session gets
# 2 KB and the rest is lost (lib/crystal-hydrate-fit.sh, which lays it out). What does
# not fit is counted, and `--full` prints it: the same lines, plain, every one whole.
#
# Singleton invariant (DL #5 in crystal-multi-root):
#   - global   — exactly 1 active workitem repo-wide (DL #11 in crystal-design)
#   - per-root — exactly 1 active workitem per resolved root (multi-root setups)
#   - off      — no invariant; explicit user override
# Violation surfaces in the header so the user notices drift rather than
# silently working on the wrong one.
#
# The text is assembled as it reads, with real newlines, and escaped once, at
# the end. Slugs, paths and items went into the JSON raw here, each caller
# escaping what it thought of: the class that took reminders.sh down in vdm
# 2.35.3 (crystal-wake DL #5).

set -u

MODE="${1:-}"

# Every git call here is a read, and a read must not rewrite .git/index: `git
# status` writes it back, and in a repository Syncthing carries between machines
# that write is a conflict copy (tests/hook-index-writes.test.sh).
export GIT_OPTIONAL_LOCKS=0

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/config-read.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/crystal-path.sh" 2>/dev/null || exit 0
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/hq-session.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/crystal-alarms.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/crystal-waits.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/sync-copies.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/reminder-emit.sh" 2>/dev/null || exit 0
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/crystal-hydrate-fit.sh" 2>/dev/null || exit 0
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/crystal-hydrate-start.sh" 2>/dev/null || exit 0

if command -v vdm_is_enabled >/dev/null 2>&1; then
  vdm_is_enabled "crystal" || exit 0

# Warm the root cache in THIS shell before anything fans out into subshells.
# The memo inside resolve_crystal_roots is process-scoped, and every use of it
# below sits inside `$(...)`, `< <(...)` or a pipeline — a subshell inherits the
# cache but cannot fill it. Without this line the tree is rescanned once per
# call site (measured: 7× per hook run on an 11-root vault).
if command -v vdm_prime_crystal_roots >/dev/null 2>&1; then
  vdm_prime_crystal_roots
fi
fi

[ "$MODE" = --full ] || cat >/dev/null 2>&1 || true

# An ordinary or focused session with a live HQ session of its project on this
# machine is a working one (hq-session-quiet, DL #2, #6): what waits for an event and
# what is past due are that session's to see, and the active crystals are still
# listed here.
hq_quiet=""
if command -v vdm_hq_quiet >/dev/null 2>&1 && vdm_hq_quiet; then hq_quiet=1; fi

NL=$'\n' SEP=$'\037'
all_items=$(find_workitems)

# Every status once, and each distinct one resolved once: asked per workitem, these were
# a dozen processes for each of a project's crystals, closed ones included, and the
# harness kills this hook at 30 seconds — 19 starts in the week to 2026-12-25 got
# nothing from it (session-start-hook-budget, DL #5).
_load_status_aliases
statuses=$(printf '%s\n' "$all_items" | _extract_status_batch)
kinds=$(printf '%s\n' "$statuses" | cut -f2- | sort -u | while IFS= read -r raw; do
  [ -n "$raw" ] || continue
  resolved=$(_apply_status_alias "$raw")
  printf '%s\t%s\t%s\n' "$raw" "$(derive_status_tier "$resolved")" "$resolved"
done)
# "<tier>\t<resolved status>\t<path>" per workitem, in the order found.
tiers=$(KINDS="$kinds" awk '
  BEGIN { n = split(ENVIRON["KINDS"], L, "\n"); for (i = 1; i <= n; i++) { split(L[i], c, "\t"); T[c[1]] = c[2] "\t" c[3] } }
  { p = index($0, "\t"); raw = substr($0, p + 1); if (raw in T) print T[raw] "\t" substr($0, 1, p - 1) }
' <<<"$statuses")
active=$(awk -F '\t' '$2 == "in-progress" { print $3 }' <<<"$tiers")
non_canon_count=$(awk -F '\t' '$1 == "non-canonical" { n++ } END { print n + 0 }' <<<"$tiers")

roots=$(resolve_crystal_roots)
roots_count=$(printf '%s\n' "$roots" | grep -c '.')

# Crystals not in work holding a promise past due. The singleton invariant sends
# a crystal to dormant, and a pause is the state in which a date is easiest to
# miss: on one machine 14 of the 22 crystals with promises past due were dormant,
# in nine projects, and the start named none of them (late-grow Sidetrack #1,
# 2026-10-25). The same goes for parking before work starts, where crystal-grow's
# Mode B sends it: 10 crystals of 319 stood in ready, draft or blocked with a date
# past due, and an HQ had to swap active and dormant to keep a topic in sight
# (crystal-wake Sidetrack #26, 2026-11-02). One line, slug, status and count; the
# dates themselves are in /vdm:crystal-cave. One pass over the whole list, a
# process more only per crystal past due, silent at zero.
parked_due=""
if [ -z "$hq_quiet" ]; then
  parked=$(awk -F '\t' '$1 == "pre-work" || $1 == "paused" { print $3 }' <<<"$tiers")
  while IFS=$'\t' read -r f od _; do
    [ "${od:-0}" -gt 0 ] 2>/dev/null || continue
    parked_status=$(F="$f" awk -F '\t' '$3 == ENVIRON["F"] { print $2; exit }' <<<"$tiers")
    _slug_into "$f" "$roots" "$roots_count"
    parked_due="${parked_due}parked${SEP}${_VDM_SLUG} (${parked_status}, ${od})${NL}"
  done < <(printf '%s\n' "$parked" | due_counts_batch | sort)
fi

# A date a crystal or a card was put off to, once it has come (crystal-wake
# DL #3, #4). lib/crystal-alarms.sh says when, and crystal-cave prints the same.
alarms=""
if [ -z "$hq_quiet" ] && [ -n "$all_items" ] && command -v crystal_alarm_text >/dev/null 2>&1; then
  alarms=$(printf '%s\n' "$all_items" | crystal_alarm_text)
fi

# Notes left without a commit by sessions that have ended (notes-ride-unnamed-commit,
# DL #3). A session's next work commit names its own paths and takes nobody else's
# notes, and the git-guard reminder says nothing on a tree of notes alone — so a
# crystal edited by a session that ended waits for a commit nobody will make.
# Measured by the machines agent, 2026-12-17: 152 such files in 21 of 159
# repositories of one machine, the oldest of each older than a week. A note
# untouched for a day is taken for one whose session has ended — by mtime, not by
# its author: an approximation, and the threshold is the field report's. Named in
# every session but an intercom one, whose inbox is its work; the remedy is the
# same where commit is granted and where it is not, and the helper tells the two
# apart. Silent at zero.
notes_left=""
if [ "${VDX_FOCUSED:-}" = 1 ] || [ "${VDX_INTERCOM:-}" != 1 ]; then
  if command -v vdm_note_filter >/dev/null 2>&1 && ntop=$(git rev-parse --show-toplevel 2>/dev/null); then
    nroots=()
    while IFS= read -r r; do [ -n "$r" ] && nroots+=("$r"); done < <(resolve_crystal_roots)
    # Only where a note can be: the roots and the memory, so a vault with
    # thousands of untracked files is not listed whole at every start.
    nlist=$(cd "$ntop" && git status --porcelain -z --no-renames --untracked-files=all \
              -- ${nroots[@]+"${nroots[@]}"} "$ntop/.claude/memory" 2>/dev/null \
            | LC_ALL=C tr '\0' '\n' | LC_ALL=C cut -c4- | vdm_note_filter "$ntop")
    if [ -n "$nlist" ]; then
      if stat -f %m / >/dev/null 2>&1; then nfmt=(-f '%m%t%N'); else nfmt=(-c "%Y"$'\t'"%n"); fi
      nnow=$(date +%s)
      notes_left=$(cd "$ntop" && printf '%s\n' "$nlist" | while IFS= read -r p; do [ -f "$p" ] && printf '%s\0' "$p"; done \
        | xargs -0 stat "${nfmt[@]}" 2>/dev/null \
        | awk -F '\t' -v now="$nnow" '
            $1 ~ /^[0-9]+$/ && now - $1 >= 86400 {
              n++; if (old == "" || $1 < old) old = $1
              if (n <= 5) list = list (n > 1 ? ", " : "") $2
            }
            END {
              if (n) printf "%d\t%d\t%s%s", n, int((now - old) / 86400), list, (n > 5 ? ", +" (n - 5) " more" : "")
            }')
    fi
  fi
fi
notes_short=""
if [ -n "$notes_left" ]; then
  IFS=$'\t' read -r nl_n nl_days nl_list <<<"$notes_left"
  notes_short="📝 ${nl_n} note file(s) without a commit, the oldest ${nl_days} day(s): their sessions have ended. Commit them as they are, on their own, before you write into them: \`git add\`, then \`git-guard-prepare '<subject>' -- <paths>\`."
  notes_left="📝 ${nl_n} note file(s) without a commit, untouched for a day or more, the oldest ${nl_days} day(s): ${nl_list}. Their sessions have ended, and no commit of theirs will take them. Commit them as they are, on their own, before you write into them — \`git add -- <paths>\` and \`git-guard-prepare '<subject>' -- <paths>\` (\`command not found\`: its full path is in the [git-guard] reminder): the helper commits where the project grants it, and prints the line for the user where it does not."
fi

[ -z "$active" ] && [ "$non_canon_count" -eq 0 ] && [ -z "$parked_due" ] && [ -z "$alarms" ] && [ -z "$notes_left" ] && exit 0

singleton_mode=$(derive_singleton_mode 2>/dev/null || printf 'global')

# Detect singleton violation. Active count is the line count when non-empty.
active_count=0
if [ -n "$active" ]; then
  active_count=$(printf '%s\n' "$active" | grep -c '.' 2>/dev/null || echo 0)
fi

# "<slug>\037<open>\037<overdue>\037<path>\037<last-updated>\037<kind>\037<step>" per
# active workitem, in the order found: kind and step are where to start on it
# (lib/crystal-hydrate-start.sh) — `block`, its own word; `item`, its first open item
# that waits for no event; `wait`, all of them do; empty, nothing is open. One awk
# reads all of them. A promise whose due date (`(due:)`, `[due::]`,
# `⏰ <date>`) has passed is counted here, because session start is the moment a stale
# checklist is still cheap to notice: the failure it answers to is a checklist that
# reads as current for six weeks (checkbox-decay-signal, field report from executor).
# Silent at zero: the marker is optional, so most crystals show nothing.
active_rows=""
if [ -n "$active" ]; then
  active_rows=$({ sed "s/^/$(printf '\t')/" <<<"$active"; crystal_start_batch <<<"$active"; } \
    | awk -v today="$(_vdm_today)" -v quiet="$hq_quiet" '
        substr($0, 1, 1) == "\t" { order[++n] = substr($0, 2); next }
        substr($0, 1, 1) == "\002" {
          split(substr($0, 2), c, "\t")
          if (c[2] == "U") upd[c[1]] = c[3]
          else if (c[2] == "N") next_actions[c[1]] = c[3]
          else if (!(c[1] in block)) block[c[1]] = c[3]
          next
        }
        {
          p = index($0, "\t"); f = substr($0, 1, p - 1); open[f]++
          if ($0 !~ /(^|[ \t(\[])when:/) {
            t = substr($0, p + 1); sub(/^[ \t]*-[ \t]*\[[ \t]\][ \t]*/, "", t); gsub(/[\t\037]/, " ", t)
            if (next_actions[f] && !(f in first)) first[f] = t
            if (!(f in any)) any[f] = t
          }
          if (!quiet && match($0, /'"$_VDM_DUE_RE"'/)) {
            d = substr($0, RSTART, RLENGTH); gsub(/[^0-9-]/, "", d)
            if (d < today) od[f]++
          }
        }
        END {
          for (i = 1; i <= n; i++) {
            f = order[i]; kind = ""; step = ""
            if (f in block) { kind = "block"; step = block[f] }
            else if (f in first) { kind = "item"; step = first[f] }
            else if (f in any) { kind = "item"; step = any[f] }
            else if (open[f]) kind = "wait"
            printf "%d\037%d\037%s\037%s\037%s\037%s\n", open[f], od[f], f, upd[f], kind, step
          }
        }
      ' | while IFS="$SEP" read -r n od f rest; do
        _slug_into "$f" "$roots" "$roots_count"
        printf '%s\n' "${_VDM_SLUG}${SEP}${n}${SEP}${od}${SEP}${f}${SEP}${rest}"
      done)
fi

violation=""
case "$singleton_mode" in
  global)
    if [ "${active_count:-0}" -gt 1 ]; then
      violation="⚠ Singleton violation: ${active_count} active workitems (should be 1)."
      violation="${violation}${NL}Resolve by switching extras to status:dormant — see Decision Log #11 in crystal-design."
    fi
    ;;
  per-root)
    overflow=$(awk -F '\037' '$1 != "" { r = $1; if (!sub(/\/.*/, "", r)) r = "(root)"; if (++n[r] == 2) print r }' <<<"$active_rows")
    if [ -n "$overflow" ]; then
      violation="⚠ Singleton (per-root) violation: at least one root has multiple active workitems."
      violation="${violation}${NL}Resolve by switching extras to status:dormant in those roots."
    fi
    ;;
  off|*) : ;;
esac

# Header — singular vs plural / mode hint.
header=""
if [ -n "$active" ]; then
  if [ -n "$violation" ]; then
    header="[crystal] ${violation}"
  elif [ "${active_count:-0}" -eq 1 ]; then
    header="[crystal] Active workitem. Read it before continuing — workitem.md = source of truth (every decision → \`## Decision Log\`, every observation → \`/vdm:crystal-bud\`; chat decays under compaction):"
  else
    header="[crystal] ${active_count} active workitems (mode: ${singleton_mode}). Read the relevant one(s) — workitem.md = source of truth (every decision → \`## Decision Log\`, every observation → \`/vdm:crystal-bud\`; chat decays under compaction):"
  fi
fi

# The records of lib/crystal-hydrate-fit.sh, which decides their order and length.
records=""
rec() { local IFS="$SEP"; records="${records}$*${NL}"; }
top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$(pwd -P)
[ -z "$header" ] || while IFS= read -r line; do rec head "$line"; done <<<"$header"

# The path as it stands from the project root, where the roots were found. It was
# `crystal.path` (default docs/tasks) plus the path under the root, and a project whose
# crystals live in tasks/ was told to Read a file under docs/tasks/ that does not exist
# (late-grow, 2026-10-25).
dir="${roots%%"$NL"*}"; dir="${dir#"$top"/}"
if [ -n "$active" ]; then
  while IFS="$SEP" read -r slug n od f upd kind step; do
    # Beside a live HQ session too: where to start is a part of the crystal, not a
    # reminder (crystal-entry-point, DL #7).
    [ -z "$kind" ] || rec start "$kind" "$upd" "$slug" "$step"
    if [ "${roots_count:-1}" -le 1 ]; then
      ref="${f#"$top"/}"; regular=0
      [ "$ref" != "$dir/$slug/workitem.md" ] || regular=1
      counts="${n} open"; [ "$od" -eq 0 ] || counts="${counts}, ⏰${od} ПРОСРОЧЕНО"
      rec list "$slug" "$counts" "$ref" "$regular" "$od"
    else
      # By root, as format_active_summary groups them.
      [ "$od" -eq 0 ] || n="${n}⏰${od}"
      case "$slug" in
        */*) rec group "${slug%%/*}" "${slug#*/} (${n})" "$od" ;;
        *)   rec group "(root)" "${slug} (${n})" "$od" ;;
      esac
    fi
  done <<<"$active_rows"

  # Promises bound to an event — `when:` on an open item. Nothing watches the
  # event: the session that promised «I'll delete them once all 30 have arrived»
  # is gone, and «22 open» buries the one item holding an irreversible step
  # (a project's agent, 2026-10-23; wrap-skill DL #15). Each such item is printed, so
  # the session checks the event before anything behind it. One that names a letter
  # still ahead says when that letter checks it instead (wrap-skill DL #18): see
  # lib/crystal-waits.sh. Active crystals only, like the list above.
  if [ -z "$hq_quiet" ] && command -v crystal_waits_records >/dev/null 2>&1; then
    waits=$(printf '%s\n' "$active" | crystal_waits_records)
    [ -z "$waits" ] || records="${records}${waits}${NL}"
  fi

  # A Syncthing conflict copy beside an active workitem: another machine's session edited
  # it at the same time, and one of the two versions is only in the copy. Said before the
  # first edit; the refusal of git-guard-prepare comes hours later, when nobody remembers
  # who wrote what (docs/tasks/git-guard-worktree-sync-conflict, DL #5).
  if command -v sync_copies_of >/dev/null 2>&1; then
    while IFS= read -r f; do
      while IFS= read -r c; do
        [ -n "$c" ] || continue
        c="${f%/*}/$c"; rec copies "${c#"$top"/}"
      done < <(sync_copies_of "$f")
    done <<<"$active"
  fi
fi
records="${records}${parked_due}"
if [ -n "$alarms" ]; then
  # The first line is their heading, which the layout has of its own.
  while IFS= read -r line; do rec alarms "${line//$SEP/}"; done <<<"${alarms#*"$NL"}"
fi
[ -z "$notes_left" ] || rec notes "$notes_left" "$notes_short"
[ -z "$active" ] || rec foot "→ /vdm:crystal-cave for full view (sidetracks + decision log)."
[ "$non_canon_count" -eq 0 ] || rec foot "⚠ Non-canonical statuses: ${non_canon_count} workitems. /vdm:crystal-cave to triage."

show_all="bash \"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/crystal-hydrate.sh\" --full"
if [ "$MODE" = --full ]; then
  printf '%s' "$records" | crystal_start_fit "$show_all" "$dir" full
  printf '\n'
  exit 0
fi
context=$(printf '%s' "$records" | crystal_start_fit "$show_all" "$dir")
[ -n "$context" ] || context="[crystal] this session-start text could not be laid out: see /vdm:crystal-cave."

context=$(_vdm_json_escape "$context")
# Checked before it is printed: a hook that breaks the JSON loses the whole start
# line, and says nothing about it.
_vdm_json_text_ok "$context" || context="[crystal] this session-start text could not be made valid JSON: see /vdm:crystal-cave."

printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "SessionStart",\n    "additionalContext": "%s"\n  }\n}\n' "$context"
exit 0
