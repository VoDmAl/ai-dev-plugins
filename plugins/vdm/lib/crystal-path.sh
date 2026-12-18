#!/bin/bash
# crystal-path.sh — resolver + workitem helpers for the crystal-* suite.
#
# MIRRORED FILE — must stay byte-identical with plugins/vdm-git/lib/crystal-path.sh.
# Drift is caught by scripts/check-lib-sync.sh in .githooks/pre-commit; any change
# here MUST be applied to the vdm-git copy in the same commit.
#
# Strategy:
#   - Storage root(s) resolve through three branches, in order:
#       1. crystal.paths (array, plural) — explicit globs, expanded.
#       2. crystal.path  (string, legacy single root) — back-compat shim.
#       3. Auto-scan: find <project_root> -type d -name tasks, pruning hidden
#          segments and node_modules/vendor. Safe default in vault/monorepo
#          trees. See DL #2, #12 in docs/tasks/crystal-multi-root/workitem.md.
#   - Read-only: never creates directories. Writers (crystal-grow skill) own
#     `mkdir -p`. Hooks must survive missing roots silently.
#   - Workitem layout: folder-style (<root>/<slug>/workitem.md) is canonical
#     (DL #12); flat-style (<root>/<slug>.md) recognized for legacy compat.
#   - Status taxonomy: 4 tiers (pre-work / active / paused / terminal) — see
#     derive_status_tier(). Singleton invariant applies to the active tier
#     only (DL #5). Non-canonical statuses surfaced via audit_non_canonical().

# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config-read.sh"

# ----------------------------------------------------------------------------
# Status taxonomy (DL #10)
# ----------------------------------------------------------------------------

crystal_tier() {
  # crystal_tier <tier-name> — prints statuses belonging to tier, one per line.
  case "$1" in
    pre-work) printf '%s\n' idea draft ready ;;
    active)   printf '%s\n' in-progress ;;
    paused)   printf '%s\n' blocked dormant ;;
    terminal) printf '%s\n' done cancelled superseded ;;
    *)        return 1 ;;
  esac
}

crystal_canonical_statuses() {
  # Outputs all canonical statuses, one per line. Used by audit and validation.
  local tier
  for tier in pre-work active paused terminal; do
    crystal_tier "$tier"
  done
}

_load_status_aliases() {
  # Loads status-aliases from config into _VDM_STATUS_ALIASES_DATA, a flat
  # newline-separated `key=value` blob. Bash 3.2 compat (no associative arrays).
  #
  # Remembered only in the shell that runs this, and only for one place: the
  # key is the working directory plus git's own location variables, the key
  # lib/config-path.sh uses for the project root, so a caller that moves is
  # answered from the project it is in now. The comment here used to say "once
  # per shell process", and it held only for a shell that called this itself.
  # Every per-workitem caller arrives from `$(...)`, where the memo is set and
  # thrown away with the subshell, so each workitem read the config again: one
  # `jq` per workitem wherever a project has a config (Sidetrack #13,
  # cc-vdm-plugins → docs/tasks/crystal-wake/workitem.md). The loops below call
  # this once before they fan out, and so must any script with a loop of its own.
  local key="$PWD|${GIT_DIR-}|${GIT_WORK_TREE-}"
  [ "${_VDM_STATUS_ALIASES_KEY-}" = "$key" ] && return 0
  _VDM_STATUS_ALIASES_KEY="$key"
  _VDM_STATUS_ALIASES_DATA=""
  command -v jq >/dev/null 2>&1 || return 0
  local cfg
  cfg=$(resolve_config_path 2>/dev/null) || return 0
  [ -f "$cfg" ] || return 0
  _VDM_STATUS_ALIASES_DATA=$(jq -r '
    .crystal["status-aliases"] // {} | to_entries[] | "\(.key)=\(.value)"
  ' "$cfg" 2>/dev/null)
}

_apply_status_alias() {
  # _apply_status_alias <raw-status> — returns alias target if mapped, else raw.
  local raw="$1"
  _load_status_aliases
  [ -z "$_VDM_STATUS_ALIASES_DATA" ] && { printf '%s\n' "$raw"; return; }
  local line
  while IFS= read -r line; do
    case "$line" in
      "$raw="*) printf '%s\n' "${line#*=}"; return ;;
    esac
  done <<<"$_VDM_STATUS_ALIASES_DATA"
  printf '%s\n' "$raw"
}

derive_status_tier() {
  # derive_status_tier <status> — prints tier name ("pre-work"/"active"/
  # "paused"/"terminal") or "non-canonical". Aliases applied transparently.
  local status="$1"
  local resolved tier candidate
  resolved=$(_apply_status_alias "$status")
  for tier in pre-work active paused terminal; do
    while IFS= read -r candidate; do
      [ "$candidate" = "$resolved" ] && { printf '%s\n' "$tier"; return 0; }
    done < <(crystal_tier "$tier")
  done
  printf 'non-canonical\n'
}

# ----------------------------------------------------------------------------
# Root resolution (DL #3, #9, #12)
# ----------------------------------------------------------------------------

_expand_globs_under_root() {
  # _expand_globs_under_root <project-root> <newline-separated-globs>
  # Each glob expands via bash nullglob/globstar inside a subshell so settings
  # don't leak. Absolute globs respected; relative resolved against project root.
  local project_root="$1" globs="$2"
  (
    # `globstar` arrived in bash 4.0 and macOS still ships 3.2, where the bare
    # `shopt -s nullglob globstar` form printed
    #   shopt: globstar: invalid shell option name
    # on stderr — which, from a PostToolUse hook, lands in front of the
    # assistant as the first line of the canon verdict. Noise in a gate's own
    # output is how gates get switched off.
    #
    # Setting them separately silences that, but the quiet half is worse and is
    # NOT silenced: without globstar, `**` degrades to `*` and matches exactly
    # one level. `packages/**/tasks` then finds `packages/x/tasks` and misses
    # `packages/x/y/tasks` — a root that is simply never scanned, with nothing
    # said. That is the suite's recurring failure: the mechanism quietly
    # substituted its own scope. So when it actually matters — a `**` glob on a
    # shell that cannot expand it — say so.
    # shellcheck disable=SC3044
    shopt -s nullglob
    local have_globstar=yes
    shopt -s globstar 2>/dev/null || have_globstar=no

    local glob expanded e warned=no
    while IFS= read -r glob; do
      [ -n "$glob" ] || continue
      glob="${glob%/}"
      case "$glob" in
        *'**'*)
          if [ "$have_globstar" = no ] && [ "$warned" = no ]; then
            warned=yes
            {
              printf 'crystal-path: this shell (bash %s) has no `globstar`, so `**` matches\n' \
                "${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}"
              printf '              a single level only. Roots nested deeper than one directory\n'
              printf '              are NOT scanned. Affected glob: %s\n' "$glob"
              printf '              Fix: run under bash >= 4, or list the roots explicitly in\n'
              printf '              crystal.paths instead of using `**`.\n'
            } >&2
          fi
          ;;
      esac
      case "$glob" in
        /*) expanded=( $glob ) ;;
        *)  expanded=( "$project_root"/$glob ) ;;
      esac
      for e in "${expanded[@]}"; do
        [ -d "$e" ] && printf '%s\n' "$e"
      done
    done <<<"$globs"
  ) | sort -u
}

_extract_tasks_dirs_from_git_files() {
  # stdin: tracked file paths (one per line, relative); stdout: distinct
  # `<prefix>/tasks` directories (each printed once, with no trailing slash).
  awk -F/ '
    {
      for (i = 1; i <= NF; i++) {
        if ($i == "tasks") {
          p = $1
          for (j = 2; j < i; j++) p = p "/" $j
          p = (i == 1) ? "tasks" : p "/tasks"
          if (!(p in seen)) { seen[p] = 1; print p }
          break
        }
      }
    }
  '
}

_ignored_workitems() {
  # _ignored_workitems — run from the project root. NUL-terminated paths of the
  # workitems git has been told to ignore (.gitignore, .git/info/exclude, the
  # global excludes file): the owner keeps the crystals out of the repository,
  # not out of sight. `--exclude-standard` drops them, so the suite answered "No
  # crystals found" in a project with three active ones, and its session start
  # said nothing for three days over two overdue items (crystal
  # crystal-roots-git-excluded, 2026-11-13; four more projects by 2026-12-17).
  #
  # `--directory` keeps git from descending: an ignored tree comes back as one
  # entry — `tasks/` itself, one crystal's folder, or the parent of `tasks/`
  # (`docs/`). Each is asked for its workitem.md by path, with no walk: `find`
  # three levels down the ignored data of a note vault took the scan from 0.2 s
  # to 4.7 s, and every hook pays it. So a `tasks/` two levels inside an ignored
  # tree is not found; it needs `crystal.paths`. Unlike the visible scan this one
  # wants a workitem.md: ignored trees are where generated `tasks/` live. Hidden
  # segments are left out for the same reason — `.claude/worktrees/` holds whole
  # checkouts — and so is a directory that is a repository of its own.
  local e w
  while IFS= read -r -d '' e; do
    case "/$e" in */.*|*/node_modules/*|*/vendor/*) continue ;; esac
    case "$e" in
      */) [ ! -e "${e}.git" ] || continue
          case "/$e" in
            */tasks/)   set -- "$e"*/workitem.md ;;
            */tasks/*/) set -- "${e}workitem.md" ;;
            *)          set -- "${e}tasks/"*/workitem.md ;;
          esac ;;
      *)  set -- "$e" ;;
    esac
    for w in "$@"; do
      case "/$w" in */tasks/*/workitem.md) [ ! -f "$w" ] || printf '%s\0' "$w" ;; esac
    done
  done < <(git ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null)
}

_auto_scan_tasks_dirs() {
  # _auto_scan_tasks_dirs <project-root>
  # Default discovery: any `tasks/` directory under root. Hidden segments
  # (cs:s2-605) and common dependency dirs (node_modules, vendor) excluded.
  #
  # Two implementations, picked at runtime:
  #   - git ls-files (fast — ~50ms on vault) when inside a git work tree
  #   - find fallback (~4s on large trees) for non-git repos (cs:p2-85f4 —
  #     projects without git must still work)
  local root="$1"
  [ -d "$root" ] || return 0

  if command -v git >/dev/null 2>&1 && \
     ( cd "$root" 2>/dev/null && git rev-parse --is-inside-work-tree >/dev/null 2>&1 ); then
    # `--others --exclude-standard` alongside the index: a `tasks/` tree that
    # crystal-grow has just written but nobody has `git add`ed yet is on disk
    # and NOT in `git ls-files`. Without this the whole suite is blind to it —
    # hydrate shows nothing, cave says "No crystals found", the capture
    # reminder finds no active workitem and stays silent — for the entire
    # window between grow and the next `git add`, which is every session.
    # Verified 2026-09-05 on a fresh `git init`: 0 roots before the flag, 1
    # after. Same single process, so the speed the git branch exists for is
    # kept; the tempting alternative — "empty result ⇒ fall through to find" —
    # would pay a ~4s tree walk in every repo that simply has no crystals.
    #
    # -z, and every tool after it in the C locale. In line form git quotes any
    # path holding a byte outside ASCII, so a crystal whose every path under
    # tasks/ held one came out as the root `…/"docs/tasks`, which exists
    # nowhere. Raw, the bytes then meet macOS `tr` and `sort`, which in a UTF-8
    # locale stop at — or drop the whole list over — one name that is not
    # UTF-8; APFS will not store such a name, a git index will. The prefix is
    # per command because this file is sourced: an `export` would change the
    # caller's locale (Sidetrack #9, docs/tasks/crystal-wake/workitem.md).
    #
    # And only directories that are there. The index can name a `tasks/` that is
    # not on disk — deleted and not yet staged, or named in bytes APFS refuses.
    # Such a root sorted ahead of the real ones and handed its bytes to every
    # consumer; the completion guard, joining roots with `tr`, lost `docs/tasks`
    # behind it (Sidetrack #12). `if`, not `&&`: a last root that fails the test
    # must not turn the pipeline's status false under a caller's `set -e`.
    ( cd "$root" 2>/dev/null && { git ls-files -z --cached --others --exclude-standard 2>/dev/null
                                  _ignored_workitems; } ) \
      | LC_ALL=C tr '\0' '\n' \
      | LC_ALL=C _extract_tasks_dirs_from_git_files \
      | LC_ALL=C awk -v r="$root/" '/./{ print r $0 }' \
      | LC_ALL=C grep -vE '/(node_modules|vendor)/' \
      | LC_ALL=C sort -u \
      | while IFS= read -r d; do if [ -d "$d" ]; then printf '%s\n' "$d"; fi; done
    return 0
  fi

  # Non-git fallback. cd-ing into root makes the `*/.*` path test see only
  # post-root segments, so a repo placed under a hidden path still scans.
  (
    cd "$root" 2>/dev/null && \
    find . \
      \( -path '*/.*' -o -name 'node_modules' -o -name 'vendor' \) -prune -o \
      -type d -name tasks -prune -print 2>/dev/null
  ) | awk -v r="$root/" '/./{ sub(/^\.\//, r); print }' | sort -u
}

_resolve_crystal_roots_uncached() {
  # Inner resolver — does the actual work. Cached wrapper below.
  local project_root
  project_root=$(git rev-parse --show-toplevel 2>/dev/null) || project_root=$(pwd)

  # 1. crystal.paths — explicit array of globs
  local paths_out
  paths_out=$(vdm_config_read_array "crystal" "paths" 2>/dev/null)
  if [ -n "$paths_out" ]; then
    _expand_globs_under_root "$project_root" "$paths_out"
    return 0
  fi

  # 2. crystal.path — legacy single root (back-compat)
  local singular
  singular=$(vdm_config_read "crystal" "path" "__VDM_UNSET__")
  if [ "$singular" != "__VDM_UNSET__" ] && [ -n "$singular" ]; then
    singular="${singular%/}"
    case "$singular" in
      /*) printf '%s\n' "$singular" ;;
      *)  printf '%s/%s\n' "$project_root" "$singular" ;;
    esac
    return 0
  fi

  # 3. Auto-scan
  _auto_scan_tasks_dirs "$project_root"
}

resolve_crystal_roots() {
  # Outputs zero or more absolute root paths, one per line.
  # Memoized at shell-process scope — hooks call this from many places per
  # invocation (extract_slug per file, format_active_summary, derive_singleton_mode);
  # auto-scan on a large tree (e.g. vault's `attachments/` with 7000+ files)
  # is multi-second. The cache makes a single hook call O(1) instead of O(N²).
  # Cache lifetime: the lib-sourcing process. Re-source the lib to invalidate.
  if [ -n "${_VDM_CRYSTAL_ROOTS_LOADED:-}" ]; then
    [ -n "$_VDM_CRYSTAL_ROOTS_CACHE" ] && printf '%s\n' "$_VDM_CRYSTAL_ROOTS_CACHE"
    return 0
  fi
  _VDM_CRYSTAL_ROOTS_CACHE=$(_resolve_crystal_roots_uncached)
  _VDM_CRYSTAL_ROOTS_LOADED=1
  [ -n "$_VDM_CRYSTAL_ROOTS_CACHE" ] && printf '%s\n' "$_VDM_CRYSTAL_ROOTS_CACHE"
  return 0
}

resolve_crystal_root() {
  # Backward-compat wrapper — returns first root or empty. Callers that need
  # full multi-root awareness must use resolve_crystal_roots directly.
  resolve_crystal_roots | head -n 1
}

vdm_prime_crystal_roots() {
  # Populate the root cache IN THE CALLING SHELL. Call once, early, from any
  # script that will later resolve roots — before the first `$(...)`, `< <(…)`
  # or pipeline that reaches resolve_crystal_roots.
  #
  # Why this exists: the memo above is process-scoped, and every caller in the
  # suite reaches it from inside a subshell — `count=$(resolve_crystal_roots |
  # …)`, `done < <(resolve_crystal_roots)`, and `resolve_crystal_root`'s own
  # `| head -n 1`. A subshell inherits the parent's variables but cannot write
  # back, so `_VDM_CRYSTAL_ROOTS_LOADED` was set in a child and thrown away
  # every single time. The cache had never once been hit across processes, while
  # its own comment claimed it made a hook call O(1).
  #
  # Measured 2026-09-05 on an 11-root vault: `_auto_scan_tasks_dirs` ran SEVEN
  # times per hook invocation. Priming here makes every later subshell inherit
  # a warm cache, so it runs once.
  #
  # The obligation to call this is enforced by a test, not by memory:
  # tests/crystal-path.test.sh asserts one scan per hook run.
  resolve_crystal_roots >/dev/null 2>&1
  return 0
}

vdm_real_path_of() {
  # vdm_real_path_of <path> — the path with symlinks resolved, for a path whose
  # directories may not exist yet: the first workitem's crystal folder is made
  # by the write itself. The nearest existing ancestor is resolved, and the rest
  # is appended as it stands.
  local p="$1" tail=""
  while [ ! -d "$p" ] && [ "$p" != "/" ] && [ "$p" != "." ]; do
    tail="/$(basename "$p")$tail"
    p=$(dirname "$p")
  done
  printf '%s%s' "$(cd "$p" 2>/dev/null && pwd -P)" "$tail"
}

vdm_note_filter() {
  # vdm_note_filter [-v] <top> — stdin: paths relative to the work tree <top>,
  # one per line; prints those that are the assistant's notes, or with -v those
  # that are not. A note is a file under a crystal root (resolved from where the
  # caller stands: the configured roots or the auto-scan) or in .claude/memory/.
  # Not docs/llm/: a long-lived doc is part of the work it documents.
  #
  # The one definition of a note. The git-guard reminder asks it whether a tree
  # holds notes alone; an intercom session's `close` asks it which of the files
  # it wrote are notes; the session start asks it for notes left without a commit
  # (docs/tasks/notes-ride-unnamed-commit, DL #3). Kept apart, the three drifted
  # the moment one of them learned a new root.
  local inv=0 top roots
  [ "${1:-}" = "-v" ] && { inv=1; shift; }
  top="${1%/}"
  roots=$(resolve_crystal_roots 2>/dev/null)
  ROOTS="$roots" TOP="$top/" INV="$inv" LC_ALL=C awk '
    BEGIN { n = split(ENVIRON["ROOTS"], r, "\n"); inv = ENVIRON["INV"] + 0 }
    /./ {
      note = (index($0, ".claude/memory/") == 1)
      for (i = 1; i <= n && !note; i++)
        if (r[i] != "" && index(ENVIRON["TOP"] $0, r[i] "/") == 1) note = 1
      if (note != inv) print
    }'
}

vdm_first_root_for() {
  # vdm_first_root_for <real path> — the tasks/ directory that writing <path>
  # would turn into a crystal root, or nothing. Discovery finds a root by the
  # files in it, so a repository's first workitem is written while there is no
  # root yet, and a PreToolUse gate that asks resolve_crystal_roots lets it
  # through unchecked (canon-gate-scope DL #8, Sidetrack #5). The shape is the
  # one auto-discovery would find once the file exists — `…/tasks/<slug>/workitem.md`
  # or `…/tasks/<slug>.md` in the project, no hidden segment, no vendor tree.
  # Auto-discovery only: with roots in the config, the config names them.
  local path="$1" top rel cand
  [ -z "$(vdm_config_read_array crystal paths 2>/dev/null)" ] || return 0
  [ "$(vdm_config_read crystal path __VDM_UNSET__ 2>/dev/null)" = "__VDM_UNSET__" ] || return 0
  case "$path" in
    */tasks/*/workitem.md) cand=$(dirname "$(dirname "$path")") ;;
    */tasks/*.md)          cand=$(dirname "$path") ;;
    *) return 0 ;;
  esac
  [ "$(basename "$cand")" = "tasks" ] || return 0
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$(pwd -P)
  case "$cand" in
    "$top"/*) rel="${cand#"$top"/}" ;;
    *) return 0 ;;
  esac
  case "/$rel/" in
    */.*|*/node_modules/*|*/vendor/*) return 0 ;;
  esac
  printf '%s\n' "$cand"
}

vdm_crystal_walk_prunes() {
  # Prints the `find` prune expression for "has work happened since this
  # workitem?" — the crystal roots, noise directories by name, and the
  # project's crystal.capture-exclude — for the caller to use as
  #   eval "find . \\( $prunes \\) -prune -o … -type f -print"
  # Run it from the project root, after vdm_prime_crystal_roots.
  #
  # One rule for every walk that asks the question. The Stop hook kept its own
  # copy, with `-not -path` (which still descends into every excluded
  # directory) and without capture-exclude, after the capture reminder had been
  # fixed: on an 11-crystal note vault it walked the whole tree once per crystal,
  # 10 s a walk, and hit its 30 s ceiling on 96 of its 115 recorded runs in a week
  # (docs/tasks/hook-timeout-fail-open, DL #9). Since 2026-10-25 the Stop hook
  # does not walk at all (late-grow DL #7); the capture reminder is the caller.
  #
  # `-prune` skips a subtree outright. Each pattern is single-quoted inside the
  # string, so the caller's eval hands the glob to `find` instead of expanding it.
  local prunes="" pwd_phys r rel n x sq="'"
  # Roots come back as PHYSICAL paths (git resolves symlinks for the toplevel)
  # while $PWD may be the logical one — on macOS /tmp and /var are symlinks
  # into /private. Strip against both; otherwise the prune never matches, the
  # crystal root is scanned like source, and every sibling file under tasks/
  # counts as "evidence".
  pwd_phys=$(pwd -P 2>/dev/null) || pwd_phys="$PWD"
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    rel="${r#"$pwd_phys"/}"
    if [ "$rel" = "$r" ]; then rel="${r#"$PWD"/}"; fi
    # The string goes through the caller's eval, and a directory's name is not
    # ours: a repository cloned with `x'$(cmd)'/tasks/` in it had the command run
    # at the next prompt. `?` matches the quote for `find` and ends nothing here.
    rel="${rel//$sq/?}"
    case "$rel" in
      /*) prunes="${prunes:+$prunes -o }-path '$rel'" ;;
      *)  prunes="${prunes:+$prunes -o }-path './$rel'" ;;
    esac
  done < <(resolve_crystal_roots 2>/dev/null)

  # Noise matched by name, so nested copies are pruned too. `.stversions` is
  # Syncthing's archive of replaced versions: its files are newer than a
  # workitem because a sync arrived, not because work happened — 139k of the
  # vault's 279k files, and 3.4 s of a 4.1 s walk.
  for n in .git node_modules vendor .claude .serena .obsidian .stversions; do
    prunes="${prunes:+$prunes -o }-name '$n'"
  done

  # Project-declared exclusions (crystal.capture-exclude, array of paths
  # relative to the project root). The standard noise list covers tooling
  # dirs; a content-heavy repo — a note vault, a media archive, a dataset —
  # carries tens of thousands of files that are content, not source, and
  # walking them is the whole cost. Absent config = scan everything, which is
  # the right default for a code repo.
  if command -v vdm_config_read_array >/dev/null 2>&1; then
    while IFS= read -r x; do
      [ -n "$x" ] || continue
      x="${x#./}"
      x="${x%/}"
      case "$x" in
        *"'"*) continue ;;
        /*) prunes="${prunes:+$prunes -o }-path '$x'" ;;
        *)  prunes="${prunes:+$prunes -o }-path './$x'" ;;
      esac
    done < <(vdm_config_read_array "crystal" "capture-exclude" 2>/dev/null)
  fi
  printf '%s' "$prunes"
}

# ----------------------------------------------------------------------------
# Singleton mode (DL #5)
# ----------------------------------------------------------------------------

derive_singleton_mode() {
  # Prints "global" / "per-root" / "off".
  # Explicit override wins; otherwise derives from number of resolved roots.
  local override
  override=$(vdm_config_read "crystal" "singleton" "__VDM_UNSET__")
  case "$override" in
    global|per-root|off) printf '%s\n' "$override"; return 0 ;;
    auto|__VDM_UNSET__|"") : ;;
    *) ;;
  esac
  local count
  count=$(resolve_crystal_roots | grep -c '.' 2>/dev/null || true)
  if [ "${count:-0}" -le 1 ]; then
    printf 'global\n'
  else
    printf 'per-root\n'
  fi
}

# ----------------------------------------------------------------------------
# Workitem discovery
# ----------------------------------------------------------------------------

find_workitems() {
  # Outputs all candidate workitem file paths across ALL resolved roots.
  # Folder-style (<root>/<slug>/workitem.md), then flat-style (<root>/<slug>.md).
  # Sorted, deduped. Empty output when no roots resolved or no roots exist.
  #
  # TWO find processes total, not two per root. `find` takes any number of
  # starting points and applies -mindepth/-maxdepth relative to each of them, so
  # passing all roots at once is exactly equivalent to the per-root loop this
  # replaces — at O(1) spawns instead of O(roots). Same reason as
  # _extract_status_batch: a process count that grows with the input degrades
  # with machine load, and a repo with many roots (a vault of per-project
  # `tasks/` dirs — 11 of them in the field report) is precisely the repo where
  # this runs inside a hook with a timeout.
  local root n=0
  local roots
  roots=()
  while IFS= read -r root; do
    [ -n "$root" ] || continue
    [ -d "$root" ] || continue
    roots[$n]="$root"
    n=$((n + 1))
  done < <(resolve_crystal_roots)
  # Guarded rather than relying on "${roots[@]}" with an empty array: under
  # `set -u` (which every calling hook sets) bash 3.2 treats that as unbound.
  [ "$n" -eq 0 ] && return 0
  {
    find "${roots[@]}" -mindepth 2 -maxdepth 2 -type f -name 'workitem.md' 2>/dev/null
    find "${roots[@]}" -mindepth 1 -maxdepth 1 -type f -name '*.md' 2>/dev/null
  } | sort -u
}

# The frontmatter reader: one awk program behind every function that reads a
# key, for one file or for a list. Keys are read between the first two `---`
# lines, the first occurrence of a key wins, trailing space and a surrounding
# quote are stripped; a key is matched as a regular expression anchored at the
# start of the line. The keys arrive in the environment (_VDM_FM_KEYS,
# space-separated) and the values land in fm_val[1..nkeys], so a caller that
# needs five fields of fifty files pays one process, not two hundred and fifty
# (Sidetrack #14, cc-vdm-plugins → docs/tasks/crystal-wake/workitem.md). The
# single-file reader and the status batch each carried a copy of these rules,
# with a comment asserting that the copies agreed; now there is nothing to agree.
# Files are opened with getline, so a path is never read as an awk assignment
# and a file that is not there costs nothing.
_VDM_FRONTMATTER_AWK='
  function fm_read(file,   line, count, i, v) {
    for (i = 1; i <= nkeys; i++) { fm_val[i] = ""; fm_got[i] = 0 }
    count = 0
    while ((getline line < file) > 0) {
      if (line ~ /^---[[:space:]]*$/) {
        count++
        if (count == 2) break
        continue
      }
      if (count != 1) continue
      for (i = 1; i <= nkeys; i++) {
        if (!fm_got[i] && match(line, "^" fm_key[i] "[[:space:]]*:[[:space:]]*")) {
          v = substr(line, RSTART + RLENGTH)
          sub(/[[:space:]]+$/, "", v)
          gsub(/^["\047]|["\047]$/, "", v)
          fm_val[i] = v
          fm_got[i] = 1
        }
      }
    }
    close(file)
  }
  BEGIN { nkeys = split(ENVIRON["_VDM_FM_KEYS"], fm_key, " ") }
'

extract_frontmatter_field() {
  # extract_frontmatter_field <file> <field>
  # Reads the YAML frontmatter (between leading `---` markers) and prints the
  # value for the given top-level key, or nothing if absent. No quoting fixups —
  # we only consume simple scalar values (status, slug, session-type, etc.).
  local file="$1" field="$2"
  [ -f "$file" ] || return 0
  _VDM_FM_KEYS="$field" _VDM_FM_FILE="$file" awk "$_VDM_FRONTMATTER_AWK"'
    BEGIN { fm_read(ENVIRON["_VDM_FM_FILE"]); if (fm_got[1]) print fm_val[1] }
  ' 2>/dev/null
}

_extract_frontmatter_batch() {
  # _extract_frontmatter_batch <key>... — reads workitem paths on stdin and
  # prints "<path>␟<value>␟…" for every one, a value per key in the order
  # given, empty where the key is absent. One awk for the whole list.
  #
  # The separator is the unit separator, \037, not a tab: tab is whitespace
  # to `read`, which folds a run of them into one, and every empty value
  # would pull the next one into its place.
  local IFS=' '
  _VDM_FM_KEYS="$*" awk "$_VDM_FRONTMATTER_AWK"'
    $0 != "" {
      fm_read($0)
      out = $0
      for (i = 1; i <= nkeys; i++) out = out "\037" fm_val[i]
      print out
    }
  ' 2>/dev/null
}

_extract_status_batch() {
  # Reads workitem paths on stdin; prints "<path>\t<status>" for every file
  # whose frontmatter carries a `status:`. Files without one are dropped.
  #
  # ONE awk process for the whole list — not one per file. The per-file spawn
  # was the hot phase of every hook that resolves active workitems: it scales
  # with machine load rather than with repository size, so it degrades exactly
  # when the machine is busy and the hook's time budget matters most. Measured
  # on an 80k-file vault (51 candidates): 5.6s cold idle, 15.3s at load
  # average 101 — the one phase that alone overran a 15s hook timeout, while
  # the tree walk beside it barely moved.
  #
  # Paths arrive on stdin rather than argv so the batch is not bounded by
  # ARG_MAX; awk opens each with getline and closes it immediately.
  _VDM_FM_KEYS=status awk "$_VDM_FRONTMATTER_AWK"'
    $0 != "" { fm_read($0); if (fm_val[1] != "") print $0 "\t" fm_val[1] }
  ' 2>/dev/null
}

filter_status() {
  # filter_status <expected-status>|tier:<tier-name>
  # Reads file paths on stdin; prints only those whose frontmatter `status`
  # matches the argument (after status-alias resolution). When called with
  # `tier:active` etc, prints all files in that tier. Files without `status:`
  # are dropped — those are artifacts, not workitems (DL #12 collateral).
  local expected="$1"
  local match_tier=""
  case "$expected" in
    tier:*) match_tier="${expected#tier:}" ;;
  esac
  # Status extraction is batched into a single awk (see _extract_status_batch);
  # alias resolution and tier derivation stay here, so the rule that maps a raw
  # status to a canonical one has exactly one home. Aliases are loaded in this
  # shell, before the pipe: the loop behind it and every `$(...)` inside it
  # inherit them, and none can load them for the others (_load_status_aliases).
  _load_status_aliases
  _extract_status_batch | {
    local f raw resolved tier
    while IFS=$'\t' read -r f raw; do
      [ -n "$f" ] || continue
      [ -n "$raw" ] || continue
      resolved=$(_apply_status_alias "$raw")
      if [ -n "$match_tier" ]; then
        tier=$(derive_status_tier "$resolved")
        if [ "$tier" = "$match_tier" ]; then
          printf '%s\n' "$f"
        fi
      else
        if [ "$resolved" = "$expected" ]; then
          printf '%s\n' "$f"
        fi
      fi
    done
  }
  # Explicit return — guard against the pipeline's exit code being non-zero
  # when the final iteration takes the no-match branch (bash returns the
  # last command's status, and `[ ... ] = ... ]` returns 1 on no match).
  return 0
}

audit_non_canonical() {
  # Reads file paths on stdin; outputs only paths whose `status:` is
  # non-canonical (after alias resolution). Files without `status:` are
  # skipped — they're artifacts, not workitems with broken metadata.
  #
  # Statuses are read the way filter_status reads them: one awk for the whole
  # list, aliases loaded once before the loop. This ran extract_frontmatter_field
  # — an awk — per workitem, and crystal-hydrate and crystal-stop-reminder call
  # it at every session start and at the end of every turn (Sidetrack #13).
  _load_status_aliases
  _extract_status_batch | {
    local f raw resolved
    while IFS=$'\t' read -r f raw; do
      [ -n "$f" ] || continue
      [ -n "$raw" ] || continue
      resolved=$(_apply_status_alias "$raw")
      if [ "$(derive_status_tier "$resolved")" = "non-canonical" ]; then
        printf '%s\n' "$f"
      fi
    done
  }
  return 0
}

# The one place that decides what an obligation IS. Fenced code blocks are
# excluded: a `- [ ]` inside ``` is a documentation example — the shape being
# explained, not a promise being made. Proved by construction 2026-09-04, when
# checkbox-decay-signal's own workitem (which documents the `(due:)` syntax in a
# fence) reported a phantom overdue promise, and `count_unchecked` agreed with
# it: the workitem that explains the format could never have been closed.
#
# The awk state machine is shared by every obligation-shaped question so the
# fence rule has ONE home; callers that need a different projection of the same
# lines (overdue, malformed dates) pipe through it rather than re-deriving it.
#
# An item is its checkbox line AND its continuation (crystal-wake DL #1). Every
# agent here hard-wraps long items, and a `(due:)` closes the sentence — so it
# lands on the last, wrapped line. Read line by line, that date was neither
# overdue nor malformed: invisible. Measured 2026-09-25 across the machine: 3 of
# 23 live dates sat on a continuation line, one of them already overdue in
# silence; echelon had moved a fourth by hand. The continuation is every line
# indented deeper than the checkbox, blank lines inside included; it ends at a
# line no deeper than the checkbox, at the next checkbox (a nested one owns its
# own text), or at a fence that is no deeper. The COUNT is unchanged — one
# output line per checkbox — which is what keeps the three implementations of
# "what is an obligation" (here, the pre-commit gate, the PreToolUse guard) in
# agreement: they count lines, and this joins them.
_VDM_UNCHECKED_AWK='
  function indent(s) { match(s, /^[ \t]*/); return RLENGTH }
  function flush() { if (item != "") print (keyed ? cur "\t" : "") item; item = "" }
  # A new file closes the last item of the one before, under that file'"'"'s name,
  # and starts from a clean state. With one file this changes nothing.
  FNR == 1 {
    flush(); fence = 0; ind = 0
    cur = FILENAME; if (substr(cur, 1, 1) != "/") cur = substr(cur, 3)
  }
  /^[[:space:]]*(```|~~~)/ {
    if (item != "" && indent($0) <= ind) flush()
    fence = !fence
    next
  }
  fence { next }
  /^[[:space:]]*-[[:space:]]*\[([[:space:]]|x|X)\]/ {
    flush()
    ind = indent($0)
    if ($0 ~ /^[[:space:]]*-[[:space:]]*\[[[:space:]]\]/) item = $0
    next
  }
  item == "" { next }
  /^[[:space:]]*$/ { next }
  {
    if (indent($0) > ind) { t = $0; sub(/^[[:space:]]+/, "", t); item = item " " t }
    else flush()
  }
  END { flush() }
'

_unchecked_lines() {
  # Prints every unchecked item that is NOT inside a fenced block, one line per
  # item: the checkbox line with its continuation joined on by single spaces.
  local file="$1"
  [ -f "$file" ] || return 0
  awk -v keyed=0 "$_VDM_UNCHECKED_AWK" "$file" 2>/dev/null
}

_unchecked_lines_batch() {
  # The same items for a list of files: reads paths on stdin and prints
  # "<path>\t<item>" per item, one awk for the whole list, the program above
  # unchanged. A relative path goes to awk as ./path — a bare `a=b` is an
  # assignment to awk, not a file — and comes back without the ./. Only files
  # that exist and can be read are handed over: awk stops at the first it
  # cannot open, and that would silence every file after it.
  local f
  local args=()
  while IFS= read -r f; do
    [ -n "$f" ] && [ -f "$f" ] && [ -r "$f" ] || continue
    case "$f" in /*) args+=("$f") ;; *) args+=("./$f") ;; esac
  done
  [ "${#args[@]}" -gt 0 ] || return 0
  awk -v keyed=1 "$_VDM_UNCHECKED_AWK" "${args[@]}" 2>/dev/null
}

count_unchecked() {
  # Counts unchecked markdown checkboxes (`- [ ]`) in the file. The crystal-cut
  # gate (Decision Log #4 in crystal-design) generalizes "completion discipline"
  # to any unchecked checkbox in the workitem, not only items inside
  # `## Sidetracks`. Examples inside fenced blocks do not count — see above.
  local file="$1"
  [ -f "$file" ] || { printf '0\n'; return; }
  local n
  n=$(_unchecked_lines "$file" | grep -c '.' 2>/dev/null) || n=0
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  printf '%s\n' "$n"
}

# ----------------------------------------------------------------------------
# Overdue promises (checkbox-decay-signal DL #1)
# ----------------------------------------------------------------------------
#
# A checkbox has no decay signal of its own. Every other signal in this suite is
# a comparison of two artifacts on disk; an unchecked `- [ ]` has no second
# operand, so no detector — good or bad — can be written for it. The answer is
# not a cleverer scanner but a better PROJECTION (docs-distill DL #19: the rungs
# of the ladder are degrees of how far external state is projected into the
# tree). The external state of a promise is the date by which it was promised.
#
# Syntax, written by whoever makes the promise, inside the promise itself — on
# the checkbox line or anywhere in its continuation (crystal-wake DL #1: an item
# is its checkbox line plus the deeper-indented lines under it; see
# _unchecked_lines):
#
#     - [ ] verify the event lands in GA4 (due: 2026-07-22)
#     - [ ] verify the event lands in GA4 once the Friday deploy has had
#           a week of traffic (due: 2026-07-22)
#
# Optional on purpose (DL #2): most promises have no meaningful date, and
# demanding one would produce invented dates — a signal allowed to lie stops
# being read. Absent date = "not named" = soft, which is the suite's first law.
#
# "Today" is not state: it is recomputed at every run, exactly like the mtimes
# `find -newer` compares. Nothing is stored, nothing can desynchronise.

_vdm_today() {
  date +%Y-%m-%d 2>/dev/null || printf '0000-00-00'
}

# A well-formed due marker — one definition for every reader of promised dates:
# list_overdue, audit_malformed_due, due_counts_batch. It is spliced into their
# awk programs as text, not handed over with -v, which would reinterpret its
# backslashes.
#
# Three spellings, one meaning (vdm-comms-commitment-form DL #4): the crystal's
# own `(due: YYYY-MM-DD)`, and the two the commitment ledger of vdm-comms writes,
# `[due:: YYYY-MM-DD]` (its full form) and `⏰ YYYY-MM-DD` (its old one). Agents
# keep both kinds of list, and a date carries the spelling of the list it was
# learned in. Measured 2026-10-15 across this machine: 23 open checkboxes in live
# crystals carried `⏰ <date>`, some of them already past — written down, and
# seen by nobody, because only `(due:)` was read. Reading what is written beats
# flagging it: the promise needs a date someone sees, not a lesson in syntax.
# `⏰ after: <event>` names no date and stays prose here. Dataview takes the
# ledger's field in round brackets too, `(due:: YYYY-MM-DD)`, and Obsidian Tasks
# may leave one there: the same field, not the crystal's form with a stray colon,
# which this read as a broken date while the ledger read it as a date
# (pending-vault-gaps, Sidetrack #1, 2026-10-24).
_VDM_DUE_D='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
_VDM_DUE_RE='(\(due:[[:space:]]*'"$_VDM_DUE_D"'[[:space:]]*\)|\(due::[[:space:]]*'"$_VDM_DUE_D"'[[:space:]]*\)|\[due::[[:space:]]*'"$_VDM_DUE_D"'[[:space:]]*]|⏰[[:space:]]*'"$_VDM_DUE_D"')'
# A marker that claims a date: what the malformed check looks for. `⏰` is not
# in it — in the ledger's form it also opens an event (`⏰ after:`), which is
# not a broken date.
_VDM_DUE_ANY_RE='\(due:|\[due::'

list_overdue() {
  # list_overdue <file> [today]
  # Prints one line per unchecked checkbox whose due date (any spelling of
  # _VDM_DUE_RE) is in the past (strictly before today):
  # "<due-date>\t<the promise text>".
  # Silent for checked items, for undated ones, and for dates not yet reached.
  #
  # `today` is injectable so tests can pin it; production callers omit it.
  #
  # One awk over the file, not a process per line — the cost lesson from
  # crystal-capture-hook-timeout. ISO dates compare correctly as strings, so no
  # date arithmetic and no `date -d` (whose flags differ between BSD and GNU).
  local file="$1"
  local today="${2:-}"
  [ -f "$file" ] || return 0
  [ -n "$today" ] || today="$(_vdm_today)"
  _unchecked_lines "$file" | awk -v today="$today" '
    # Unchecked checkbox carrying a well-formed due date.
    {
      line = $0
      if (match(line, /'"$_VDM_DUE_RE"'/)) {
        due = substr(line, RSTART, RLENGTH)
        gsub(/[^0-9-]/, "", due)
        if (due < today) {
          # The marker goes from the text wherever it stood: `(due:)` closes
          # the sentence, `⏰` and `[due::]` often sit in the middle of it.
          text = substr(line, 1, RSTART - 1) " " substr(line, RSTART + RLENGTH)
          sub(/^[[:space:]]*-[[:space:]]*\[[[:space:]]\][[:space:]]*/, "", text)
          gsub(/[[:space:]][[:space:]]+/, " ", text)
          sub(/[[:space:]]+$/, "", text)
          print due "\t" text
        }
      }
    }
  ' 2>/dev/null
}

count_overdue() {
  # count_overdue <file> [today] — number of overdue promises. Always prints a
  # number, including 0, so callers can use it unguarded.
  local n
  n=$(list_overdue "$1" "${2:-}" | grep -c '.' 2>/dev/null) || n=0
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  printf '%s\n' "$n"
}

audit_malformed_due() {
  # audit_malformed_due <file>
  # Prints the offending lines where a checkbox carries a `due:` marker that is
  # NOT a well-formed ISO date. Missing dates are legal (see above); a MALFORMED
  # one is not, and is worse than missing: it reads as a projection while being
  # invisible to the detector. A mechanism that silently narrows its own scope
  # is this repository's recurring failure mode (docs/model/suite.md).
  local file="$1"
  [ -f "$file" ] || return 0
  _unchecked_lines "$file" | awk '
    /'"$_VDM_DUE_ANY_RE"'/ {
      if (!match($0, /'"$_VDM_DUE_RE"'/)) {
        print $0
      }
    }
  ' 2>/dev/null
}

audit_sidetracks_without_markers() {
  # Returns "#N. <title>" lines for every sidetrack card with `**Status:** open`
  # that lacks a matching inline `- [ ] ... Sidetrack #N` marker in the workitem
  # body (DL #14 in crystal-multi-root). Empty output = no orphans.
  #
  # Sidetrack cards: `### #N. <title>` followed at some point by
  # `**Status:** open[ ...]`. Decision-Log entries use `### #N / date / title`
  # (slash separator, no period) and never carry `**Status:**` — so they don't
  # collide with this parser.
  #
  # Marker recognition: `Sidetrack #N` in any open item of the body, as
  # `_unchecked_lines` reads an item: the checkbox line with its continuation, a
  # fence not counted (crystal-wake DL #1, Sidetrack #1). Typically inside a
  # `## Pending sidetracks` block, but free placement is OK. One number, one
  # marker: "Sidetracks #1 и #2" marks neither. Word-boundary on N uses
  # `[^0-9]|$` instead of `\b` for grep -E portability.
  local file="$1"
  [ -f "$file" ] || return 0

  local current_n=""
  local current_title=""
  local missing=""
  local line rest n_part status_text trimmed items="" items_read=""
  while IFS= read -r line; do
    case "$line" in
      "### #"*)
        # Strip the literal "### #" prefix — quote needed so bash doesn't read
        # the `#`s as parameter-expansion operators.
        rest="${line#"### #"}"
        # Sidetrack heading shape is "<digits>. <title>" — DL entries use
        # "<digits> / date / title" instead, so the literal period after N
        # disambiguates.
        case "$rest" in
          *.*) : ;;
          *)   current_n=""; current_title=""; continue ;;
        esac
        n_part="${rest%%.*}"
        case "$n_part" in
          ''|*[!0-9]*) current_n=""; current_title=""; continue ;;
          *) current_n="$n_part" ;;
        esac
        # Title is everything after the first period; trim leading whitespace.
        trimmed="${rest#*.}"
        trimmed="${trimmed#"${trimmed%%[![:space:]]*}"}"
        current_title="$trimmed"
        ;;
      "**Status:**"*)
        if [ -n "$current_n" ]; then
          status_text="${line#"**Status:**"}"
          status_text="${status_text#"${status_text%%[![:space:]]*}"}"
          case "$status_text" in
            open*)
              if [ -z "$items_read" ]; then items=$(_unchecked_lines "$file"); items_read=1; fi
              if ! printf '%s\n' "$items" | grep -qE "Sidetrack #${current_n}([^0-9]|$)"; then
                missing="${missing}#${current_n}. ${current_title}
"
              fi
              ;;
          esac
          current_n=""
          current_title=""
        fi
        ;;
    esac
  done < "$file"

  printf '%s' "$missing"
}

due_counts_batch() {
  # due_counts_batch [today] — reads workitem paths on stdin and prints
  # "<path>\t<overdue>\t<malformed>" for every path with at least one of either:
  # what count_overdue and audit_malformed_due answer file by file, for a whole
  # list in two processes. crystal-cave asked per workitem, three processes for
  # the overdue count and two more for the malformed ones (Sidetrack #14).
  local today="${1:-}"
  [ -n "$today" ] || today="$(_vdm_today)"
  _unchecked_lines_batch | awk -v today="$today" '
    {
      p = index($0, "\t"); f = substr($0, 1, p - 1); line = substr($0, p + 1)
      if (match(line, /'"$_VDM_DUE_RE"'/)) {
        due = substr(line, RSTART, RLENGTH)
        gsub(/[^0-9-]/, "", due)
        if (due < today) { od[f]++; seen[f] = 1 }
      } else if (line ~ /'"$_VDM_DUE_ANY_RE"'/) { bad[f]++; seen[f] = 1 }
    }
    END { for (f in seen) printf "%s\t%d\t%d\n", f, od[f], bad[f] }
  ' 2>/dev/null
}

extract_slug() {
  # extract_slug <workitem-path>
  # In single-root mode: slug is relative to root (e.g. "auth-refactor").
  # In multi-root mode: slug is `<parent>/<file-slug>` where <parent> is the
  # path segment immediately above the tasks/ root (e.g. "auth/refactor-jwt").
  # Defensive fallback to basename when path isn't rooted under any known root.
  local roots root_count
  roots=$(resolve_crystal_roots)
  root_count=$(printf '%s\n' "$roots" | grep -c '.' 2>/dev/null || echo 0)
  _slug_into "$1" "$roots" "$root_count"
  printf '%s\n' "$_VDM_SLUG"
}

_slug_into() {
  # _slug_into <workitem-path> <roots> <root-count> — extract_slug's answer, left
  # in _VDM_SLUG, from roots the caller has already resolved. No subshell and no
  # process, so a loop over every workitem can ask it per file; extract_slug
  # itself is this plus the lookup. crystal-cave paid a grep per workitem here,
  # and two more processes per workitem with several roots (Sidetrack #14).
  local file="$1" roots="$2" root_count="$3" r root="" rel="" slug p
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    case "$file" in
      "$r"/*) root="$r"; rel="${file#"$r"/}"; break ;;
    esac
  done <<<"$roots"

  if [ -z "$root" ]; then
    # basename "$file" .md — the suffix stays when it is the whole name.
    p="$file"
    while [ "${p%/}" != "$p" ] && [ "$p" != "/" ]; do p="${p%/}"; done
    p="${p##*/}"
    [ "$p" = ".md" ] || p="${p%.md}"
    _VDM_SLUG="$p"
    return 0
  fi

  case "$rel" in
    */workitem.md) slug="${rel%/workitem.md}" ;;
    *.md)          slug="${rel%.md}" ;;
    *)             slug="$rel" ;;
  esac

  if [ "${root_count:-1}" -gt 1 ] 2>/dev/null; then
    # basename "$(dirname "$root")", by the same rules as the two tools.
    p="$root"
    while [ "${p%/}" != "$p" ] && [ "$p" != "/" ]; do p="${p%/}"; done
    case "$p" in
      */*) p="${p%/*}"
           while [ "${p%/}" != "$p" ] && [ -n "$p" ]; do p="${p%/}"; done
           [ -n "$p" ] || p="/"
           [ "$p" = "/" ] || p="${p##*/}" ;;
      *)   p="." ;;
    esac
    _VDM_SLUG="$p/$slug"
  else
    _VDM_SLUG="$slug"
  fi
}

# ----------------------------------------------------------------------------
# Output formatting (DL #13)
# ----------------------------------------------------------------------------

format_active_summary() {
  # Reads workitem paths (sorted, slug order) on stdin; outputs human-readable
  # summary. Single-root → flat one-liner. Multi-root → multi-line, grouped by
  # the leading `<parent>` component of the slug, alphabetical within group.
  # Caller decides whether to wrap this in a hook envelope or print directly.
  local roots_count
  roots_count=$(resolve_crystal_roots | grep -c '.' 2>/dev/null || echo 0)
  if [ "${roots_count:-1}" -le 1 ]; then
    local first=1 line="" f slug n od
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      slug=$(extract_slug "$f")
      n=$(count_unchecked "$f")
      # Overdue is reported only when non-zero: a crystal with no dated promises
      # (the common case — the marker is optional by design) must read exactly
      # as it did before this existed.
      od=$(count_overdue "$f")
      if [ "$od" -gt 0 ]; then
        item="${slug} (${n} open, ⏰${od} overdue)"
      else
        item="${slug} (${n} open)"
      fi
      if [ $first -eq 1 ]; then
        line="$item"
        first=0
      else
        line="${line}, ${item}"
      fi
    done
    [ -n "$line" ] && printf '%s\n' "$line"
  else
    local current_group="" group_items="" f slug n od group item suffix
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      slug=$(extract_slug "$f")
      n=$(count_unchecked "$f")
      od=$(count_overdue "$f")
      suffix=""
      [ "$od" -gt 0 ] && suffix="⏰${od}"
      case "$slug" in
        */*) group="${slug%%/*}"; item="${slug#*/} (${n}${suffix})" ;;
        *)   group="(root)"; item="${slug} (${n}${suffix})" ;;
      esac
      if [ "$group" != "$current_group" ]; then
        [ -n "$current_group" ] && printf '  - %s: %s\n' "$current_group" "$group_items"
        current_group="$group"
        group_items="$item"
      else
        group_items="${group_items}, ${item}"
      fi
    done
    [ -n "$current_group" ] && printf '  - %s: %s\n' "$current_group" "$group_items"
  fi
}
