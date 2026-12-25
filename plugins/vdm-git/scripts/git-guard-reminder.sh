#!/bin/bash
# git-guard reminder. Behavior governed by .claude/vdm-plugins.json:
#   enabled=false       → never fires (note: PreToolUse blocking still applies)
#   mode=silent         → never fires
#   mode=conditional|quiet → fires only when tree has changes (commit could be near)
#   mode=smart          → fires when the tree has changes AND both throttle
#                         windows have elapsed (default)
#   mode=proactive      → fires every prompt, no throttle
# Default (no config): enabled=true, mode=smart.
#
# Windows: git-guard.throttle (seconds, default 600) and
# git-guard.throttle-turns (prompts, default 5). An emit needs BOTH elapsed —
# see lib/reminder-throttle.sh for why there are two axes.
#
# Until 2.14.0 the default was `proactive` with no throttle at all, and this
# was the ONLY reminder in the suite built that way. Measured in the field
# (executor, 2026-09-10): 1324 bytes of additionalContext on EVERY prompt
# in any git repository, while its five siblings were spending 0 on a repeat
# prompt. The asymmetry was never decided by anyone — it is what you get when a
# hook is written before the shared pattern exists and nobody goes back. The
# blocking PreToolUse guard is untouched: that is the part that actually stops
# a bad commit, and it does not depend on this text having been read.
#
# Always exits silently outside a git work tree — non-git folders cannot
# produce commits, so the reminder would only push the assistant toward
# defensive probing.

# This plugin's own directory: the version these hooks run from.
ROOT="${BASH_SOURCE[0]%/*}"; [ "$ROOT" != "${BASH_SOURCE[0]}" ] || ROOT=.
ROOT="$(cd "$ROOT/.." && pwd)"
HELPER="$ROOT/bin/git-guard-prepare"

# shellcheck disable=SC1091
. "$ROOT/lib/config-read.sh"
# shellcheck disable=SC1091
. "$ROOT/lib/reminder-throttle.sh" 2>/dev/null || true
# shellcheck disable=SC1091
. "$ROOT/lib/crystal-path.sh" 2>/dev/null || true

# Every git call here is a read, and a read must not rewrite .git/index:
# `git status` refreshes stat data and writes the index back, and on a repo
# that Syncthing carries between two machines that write is a conflict copy
# (vdx, 2026-09-30). Does NOT cover `git diff` without a revision — see
# tests/hook-index-writes.test.sh.
export GIT_OPTIONAL_LOCKS=0

vdm_is_enabled "git-guard" || exit 0

# No git work tree → no commits possible → reminder is pure noise.
# Without this guard, proactive mode pushes the assistant toward defensive
# `[ -d .git ]` probing in every non-git working directory.
# The .git the worktrees share comes from the same call: copies_notice reads it.
git_says=$(git rev-parse --is-inside-work-tree --git-common-dir 2>/dev/null) || exit 0

mode=$(vdm_get_mode "git-guard" "smart")
[ "$mode" = silent ] && exit 0

payload=$(cat 2>/dev/null || true)
sid=$(printf '%s' "$payload" | _vdm_reminder_session_id 2>/dev/null || printf 'default')

# The helper by its full path, as a shell word. The harness puts the plugin's bin/ on
# the Bash tool's PATH, and in some sessions does not: four field cases, 2026-11-01 …
# 11-23, each ending in `command not found` and a helper of another version picked
# from the cache. A hook cannot see that PATH, so the path is named always
# (docs/tasks/git-guard-helper-path-unmounted, DL #1).
q="'" q_in="'\\''"
HELPER_CALL="$HELPER"
case "$HELPER_CALL" in *[!A-Za-z0-9/._-]*) HELPER_CALL="$q${HELPER_CALL//$q/$q_in}$q" ;; esac
helper_text="If the shell answers \`command not found\`, call it as \`$HELPER_CALL\`."

# say <text> — the hook's answer, one line of JSON text.
say() {
  local text="$1"
  text=${text//\\/\\\\}; text=${text//\"/\\\"}; text=${text//$'\t'/ }; text=${text//$'\n'/ }
  text=${text//[[:cntrl:]]/ }
  printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "UserPromptSubmit",\n    "additionalContext": "%s"\n  }\n}\n' "$text"
}

# A Syncthing conflict copy of a branch ref: two machines committed on one parent,
# and one commit may have dropped out of the branch. It comes minutes after the
# commits (8.5 and 17 in the two field cases), so no check at the commit sees it,
# and nobody is told until the next prep. Said on every prompt, by whichever session
# gets one, with or without a line on record: a granted commit leaves none. A glob
# decides, so without copies nothing is started
# (docs/tasks/git-guard-commit-off-branch, DL #4). Three slashes deep, as in the
# helper's ref_copies.
copies_notice() {
  local h="${git_says#*$'\n'}/refs/heads" f any="" out
  for f in "$h"/*.sync-conflict-* "$h"/*/*.sync-conflict-* "$h"/*/*/*.sync-conflict-* "$h"/*/*/*/*.sync-conflict-*; do
    [ -f "$f" ] && { any=1; break; }
  done
  [ -n "$any" ] || return 1
  out=$("$HELPER" --ref-copies 2>/dev/null) || return 1
  [ -n "$out" ] || return 1
  say "[git-guard] Syncthing left a conflict copy of a branch in .git: two machines committed at the same time, and a commit can drop out of the branch that way. ${out}. Do that now, before any new commit, and tell the user in one line; look at \`git log\` first, another session may be at it. Delete a copy only when its commit is in the branch or brought back there. Until the copy is gone git-guard prepares nothing here, and a commit line that is waiting refuses until then: do not hand it off this turn, and do not repeat a line whose commit is named here."
}
copies_notice && exit 0

# A commit line still waiting to be run. Its full line was handed off once, and
# a conversation that moves on buries it: field case (echelon, 2026-10-23) —
# ~900 characters, then a new task, and the owner would have had to scroll back
# hundreds of lines to run it. «если она дальше чем … сотня-полторы строк то
# ее надо упаковывать в короткий bash вызов и дублировать». The helper keeps
# the line as a script with a short name; while it waits, every turn is told to
# end with that call. Every prompt, no throttle: the call is due at every turn.
# Cheap when nothing waits — one glob over the helper's own files decides
# whether to ask it at all. The glob is over records (`.meta`), not message
# files: a line whose message file was deleted outside git-guard has only its
# record left, and is named as lost (docs/tasks/git-guard-line-lifetime, DL #4).
# A line with nothing left to commit — another commit took its paths, or it ran
# on another branch — is retired by --pending itself and named here once, exit 5
# (docs/tasks/git-guard-line-taken-by-other-commit, DL #3).
# The directory is the helper's, spelled the same way there (STATE_DIR).
pending_notice() {
  local state f any="" sid_env="" out rc call what text
  state=${GIT_GUARD_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/vdm-git}; state=${state%/}
  for f in "$state"/*/*-commit-*.meta "$state"/*-commit-*.meta; do
    [ -f "$f" ] && { any=1; break; }
  done
  [ -n "$any" ] || return 1
  [ "$sid" = default ] || sid_env="$sid"
  out=$(CLAUDE_CODE_SESSION_ID="$sid_env" GIT_GUARD_SYNC_CHECK=off \
        "$HELPER" --pending 2>/dev/null)
  rc=$?
  # The condition is part of the way out: named without one, a line the user is
  # about to run is withdrawn to quiet this text
  # (docs/tasks/git-guard-withdraw-waiting-line, DL #3, #4).
  local withdraw_text="Only if the user said not to run it, or another session leads this step: \`git-guard-prepare --withdraw '<reason>'\`, and tell the user the line is void."
  case "$rc" in
    0) call=${out%%$'\n'*}; what=${out#*$'\n'}
       text="[git-guard] A commit line you handed off is still waiting to be run: ${what}. End this turn with its short call, as inline code on a line of its own — \`${call}\` — the same commit, with the message-file check and the path list inside; the full line is further up. Repeat it at the end of every turn until the user runs it (\`git-guard-prepare --pending\` prints it again), and prepare nothing new meanwhile. $withdraw_text $helper_text" ;;
    3) text="[git-guard] A commit line you handed off is still waiting to be run: ${out}. It has no short call: repeat the full line at the end of this turn if it has scrolled far up, and prepare nothing new meanwhile. $withdraw_text" ;;
    4) text="[git-guard] The commit line you handed off is lost: ${out}. Its full line and short call now fail with that reason. Prepare it again — git-guard-prepare, no --supersede needed — and hand off the new line, saying the earlier one is void. $helper_text" ;;
    5) text="[git-guard] The commit line you handed off is void, retired just now — ${out}. Its full line and short call now say so; stop repeating it. Tell the user in one line that it is no longer needed, and why. Prepare it again only where the reason says its change is not in HEAD and the change is still wanted. $helper_text" ;;
    6) text="[git-guard] The commit line you handed off was run, but its commit is outside the branch — ${out}, do not hand it off, and do not prepare the same change again. Bring the commit back before any new one and tell the user in one line. If someone undid it on purpose, leave it: the next prep retires the record." ;;
    *) return 1 ;;
  esac
  say "$text"
}
pending_notice && exit 0

# notes_only — true when every change in the work tree is one of the
# assistant's notes, as the lib defines them (vdm_note_filter: a crystal's
# files, .claude/memory/). Notes ride with a commit of the session that wrote
# them, never alone mid-work. Field case (a project, 2026-10-22): a crystal in
# the branch of a merge request under review took three of its four commits,
# each with a push — a pipeline run and an "added 1 commit" for the reviewer
# every time. Without the lib nothing is a note, and the reminder speaks.
notes_only() {
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  command -v vdm_note_filter >/dev/null 2>&1 || return 1
  [ -z "$(printf '%s\n' "$changes" | LC_ALL=C cut -c4- | vdm_note_filter -v "$top")" ]
}

# One status for every mode that reads the tree: -z so a name outside ASCII is
# not quoted, renames as an add and a delete so each line names one path.
changes=""
case "$mode" in
  conditional|quiet|smart)
    changes=$(git status --porcelain -z --no-renames 2>/dev/null | LC_ALL=C tr '\0' '\n')
    ;;
esac

case "$mode" in
  silent)
    exit 0
    ;;
  conditional|quiet)
    if [ -z "$changes" ]; then
      exit 0
    fi
    notes_only && exit 0
    ;;
  smart)
    if [ -z "$changes" ]; then
      exit 0
    fi
    throttle=$(vdm_config_read "git-guard" "throttle" "600")
    turns=$(vdm_config_read "git-guard" "throttle-turns" "5")
    if command -v _vdm_reminder_throttle_check >/dev/null 2>&1; then
      if _vdm_reminder_throttle_check "git-guard" "$throttle" "$sid" "$turns"; then
        exit 0
      fi
      _vdm_reminder_throttle_touch "git-guard" "$sid"
    fi
    # After the window, not before: the roots cost a git ls-files, paid once a
    # window rather than on every prompt of a session spent writing notes.
    notes_only && exit 0
    ;;
  proactive|*)
    ;;
esac

# The project's grant — what it lets the assistant do itself — read from the
# committed vdm-plugins.json by the helper, the one reader of it
# (docs/tasks/git-commit-privilege, DL #2, #3). Where it grants commit, the
# reminder says to commit through the prep, not to hand off a line.
grant=$("$HELPER" --grant 2>/dev/null || true)
grant_push=0
# The subject's ceiling, before the first attempt: over 21 days the helper refused
# 407 preps for length, and in 269 of the 327 sessions it was the session's first
# one (docs/tasks/git-commit-privilege, Sidetrack #1). Read and defaulted as the
# helper does it.
subject_max=$(vdm_config_read "git-guard" "subject-max" "72")
case "$subject_max" in ''|*[!0-9]*|0) subject_max=72 ;; esac
# In single quotes: the shell runs `…` and expands $… in double ones before the
# helper sees the subject (docs/tasks/git-guard-subject-quotes, DL #1). A command in
# backquotes is text there, but the PreToolUse guard stops it: stdin passes (DL #2).
subject_text="The subject is at most $subject_max characters: the helper refuses a longer one. One with an apostrophe, or a git command in backquotes, goes on stdin: \`git-guard-prepare - -- <files> <<'EOF'\`."
# Nowhere to push ⇒ no push is offered (docs/tasks/git-guard-push-without-remote,
# DL #2). A `git remote` that fails says nothing about the remotes. Not the branch's
# upstream: it changes within the turn, and git names the command itself (DL #3).
no_remote=0
if remotes=$(git remote 2>/dev/null) && [ -z "$remotes" ]; then no_remote=1; fi
case $'\n'"$grant"$'\n' in *$'\n'push$'\n'*) grant_push=1 ;; esac
case $'\n'"$grant"$'\n' in
  *$'\n'commit$'\n'*)
    if [ "$no_remote" -eq 1 ]; then
      push_text='This repository has no remote: the commits stay local, and no push is needed.'
    elif [ "$grant_push" -eq 1 ]; then
      push_text='Push is yours too: a plain `git push` once the commits of the block are in, in a Bash call of its own with nothing before, after or piped beside it, never --force, never a deletion, never --no-verify.'
    else
      push_text='Push stays with the user: when the commits are in, hand them `git push`.'
    fi
    text='[git-guard] This project lets the assistant commit itself (`git-guard.assistant` in the committed vdm-plugins.json). When a block of work is finished, run `git add <files>` and `git-guard-prepare '"'<subject>'"' -- <files>` via Bash: the helper runs its checks and makes the commit, and there is no line to hand off. '"$helper_text $subject_text"' Always name the files: the index is shared, and what another session staged is not yours to commit. A merge or a cherry-pick takes the whole index: `git-guard-prepare --whole-index '"'<subject>'"'`. One commit per finished block. Your notes (a crystal'"'"'s files, memory) ride with a commit of this session you can name, else alone before it ends: the next work commit takes only the paths it names, never what another session left. A raw `git commit` stays blocked, and never with --no-verify or a bare --amend. If the helper prints SWEPT IN / NOT COMMITTED, or a check or a hook refuses, stop and show the user rather than working around it. A change to `git-guard.assistant` itself is never yours to commit: the helper hands that line to the user. '"$push_text"
    say "$text"
    exit 0 ;;
esac

std=$(cat <<'EOF'
{
  "hookSpecificOutput": {
    "hookEventName": "UserPromptSubmit",
    "additionalContext": "[git-guard] When work warrants a commit, you (the assistant) run `git add <files>` and `git-guard-prepare '<subject>' -- <files>` yourself via Bash, naming the files this session staged: without a list the line takes the whole index, a neighbour's entries included. @SUBJECT@ @HELPER@\n\n  • ONE COMMIT PER TURN. Stage → run the helper → hand off the printed line → wait for the user. Never bundle several commits into one shell recipe, and never list `git add` or `git-guard-prepare` as steps for the user: their shell answers `command not found`.\n  • HAND OFF THE PRINTED LINE VERBATIM, as inline code — `git commit -F <path> -- <paths>`. The explicit pathspec is what keeps a parallel session's staged files out of the commit, the `[ -f … ] ||` check in front stops a dead line before any hook runs, and the `git diff … --exit-code` check after it stops an edit made after the prep and staged by nobody — never trim any of them. The helper also keeps the same commit as a short call and prints it as its second line, `# short call: sh ~/.local/state/vdm-git/sh/….sh`: while the line waits, this reminder names it on every turn — end the turn with it. Take the call from the prep's output, this reminder or `git-guard-prepare --pending` only — never build its name or pick a file from `sh/`, which holds every project's calls.\n  • AMEND NEEDS ITS OWN PATHSPEC. `git commit --amend` without `-- <paths>` takes the WHOLE index and sweeps in whatever a neighbouring session staged. Name the paths explicitly, every time.\n  • NOTES ALONE ARE NO COMMIT. A crystal's files and the assistant's memory ride with this session's next work commit or its last (/vdm:wrap); a line of notes alone only when the user asks, and never with a push to a branch whose merge request is under review.\n  • ONE LINE PER FINISHED BLOCK. Don't prepare while the user is still discussing the work or busy with a step of their own (a letter to send, a reply to wait for). A line handed off stands: edits to its paths ride with it, new files with the next commit. If the helper refuses because a line is STILL WAITING, hand off nothing new; `--supersede` only when the user reported that line failed or the block changed in substance — then say the earlier line is void. To see a prep's warnings again, `git-guard-prepare --check`: it writes nothing and leaves the waiting line as handed off — never `--supersede` for a look.\n  • If the helper prints SWEPT IN / NOT COMMITTED, the PREVIOUS commit is not what was prepared. Stop and inspect it with `git show --stat` before handing off anything new.\n  • The helper exits 1 if nothing is staged, or if the working tree differs from the index on those paths — reconcile with `git add` / `git checkout --` and re-run rather than working around it. To commit a subset of what is staged: `git-guard-prepare '<subject>' -- <path>...`.\n\n@PUSH@, and do not announce that git-guard is blocking — the user knows."
  }
}
EOF
)
# Push alone granted: the line stays, the push is the assistant's. Pattern and
# replacement go through variables: written inline inside ${std/…/…}, the
# backquotes in them are run as commands even within single quotes — a test of
# this very line ran `git commit` and `git push` (2026-11-20). An expanded
# variable is never parsed again.
if [ "$no_remote" -eq 1 ]; then
  push_to='Do not run `git commit` yourself, this repository has no remote and no push is needed'
elif [ "$grant_push" -eq 1 ]; then
  push_to='Do not run `git commit` yourself (a plain `git push` is yours here: this project grants push, never --force, never a deletion)'
else
  push_to='Do not run `git commit` / `git push` yourself'
fi
# The path goes in last: nothing in it is taken for a placeholder.
helper_json=${helper_text//\\/\\\\}; helper_json=${helper_json//\"/\\\"}
std=${std/@PUSH@/"$push_to"}
std=${std/@SUBJECT@/"$subject_text"}
std=${std/@HELPER@/"$helper_json"}
printf '%s\n' "$std"
