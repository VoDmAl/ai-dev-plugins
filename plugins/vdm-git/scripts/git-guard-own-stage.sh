#!/bin/bash
# git-guard-own-stage.sh — this session's own `git add` rides with its waiting line.
#
# A commit line refuses when a path of it was staged anew after the prep: a
# neighbouring session staging a shared file made the work tree and the index
# equal, and the line took its entry under its own message (field case,
# 2026-11-04). The index does not say who staged an entry, and the assistant's
# own edits are promised to ride with the line once it stages them. The harness
# knows who: this hook sees the session's Bash calls, before and after, and
# writes what this session staged into the line's record
# (docs/tasks/git-guard-staged-neighbour-sweep, DL #3).
#
# PreToolUse and PostToolUse / PostToolUseFailure on Bash|Monitor. It blocks
# nothing and says nothing; failing, it leaves the record as it was, and the
# line refuses and names the path. Python starts only for a command that names
# git and a subcommand writing the index, in a session with a line on record.
#
# @see plugins/vdm-git/bin/git-guard-prepare — "A path changed after it was staged"
# @see tests/git-guard-own-stage.test.sh

payload=$(cat 2>/dev/null || true)
case "$payload" in *git*) ;; *) exit 0 ;; esac
re='(add|stage|rm|mv|reset|restore|checkout|switch|apply|stash|update-index)'
[[ "$payload" =~ $re ]] || exit 0

sid=""
[[ "$payload" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] && sid="${BASH_REMATCH[1]}"
[ -n "$sid" ] || exit 0
# The helper's own spelling of the scope (session_scope there); an id outside
# this set never reaches a scope of its own here, and its line just refuses.
case "$sid" in *[!A-Za-z0-9_-]*) exit 0 ;; esac
state=${GIT_GUARD_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/vdm-git}
scope="${state%/}/${sid:0:64}"
any=""
for f in "$scope"/*-commit-*.staged; do [ -f "$f" ] && { any=1; break; }; done
[ -n "$any" ] || exit 0

command -v python3 >/dev/null 2>&1 || exit 0
printf '%s' "$payload" \
  | python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/git-guard-own-stage.py" "$scope" >/dev/null 2>&1
exit 0
