---
name: guard
description: "Git safety guard. Blocks git commit and push via pre-tool-use hook. The assistant prepares each commit (stage explicit files, write message to a temp file, hand off `git commit -F <path> -- <paths>`) without announcing the gate. Invoke manually for pre-commit review."
license: MIT
---

# git-guard - Git Safety Guard

## Purpose

Keeps `git commit` and `git push` under explicit user control. Everything else (merge, rebase, reset, checkout, add, diff, status, etc.) is allowed freely.

The user installed git-guard knowingly. The point of the gate is the **review** step, not the announcement. The assistant's job, when work is done, is to *prepare* the commit cleanly and hand the user a single copy-paste command — never to halt-and-ask "may I commit?" or to declare "git-guard is blocking me." See [Auto-prep workflow](#auto-prep-workflow) below.

## Configuration Sub-commands

`/vdm-git:guard [subcommand]` recognizes these as the first word of arguments. When no subcommand matches, behave as the regular guard skill (pre-commit review, see below).

| Subcommand | Effect on `.claude/vdm-plugins.json` → `git-guard` section |
|------------|------------------------------------------------------------|
| `off` / `disable` | Set `enabled = false` (UserPromptSubmit reminder stays silent) |
| `on` / `enable` | Set `enabled = true` |
| `proactive` | Set `mode = "proactive"` (fires every prompt — default safety reminder) |
| `conditional` | Set `mode = "conditional"` (fires only when tree has changes) |
| `quiet` | Set `mode = "quiet"` (same as conditional today; tightened in fase 3) |
| `silent` | Set `mode = "silent"` (never fires) |
| `config` / `status` | Read and display the current section |
| `reset` | Remove the `git-guard` key (revert to defaults) |

**Defaults when the section is missing:** `enabled: true`, `mode: "proactive"`.

> **Important:** these subcommands only affect the **UserPromptSubmit reminder** (the visible text). The PreToolUse blocking hook that intercepts `git commit` / `git push` is **not** affected by them and remains active; the one key it reads is `git-guard.assistant`, and only as committed (see [A project that grants commit or push](#a-project-that-grants-commit-or-push)). To fully disable git-guard in a project, uninstall the plugin.

### Config file path detection

1. `project_root` = `git rev-parse --show-toplevel` (fallback: `pwd`)
2. If `<project_root>/.claude/` exists → `<project_root>/.claude/vdm-plugins.json`
3. Else if `<project_root>/.qwen/` exists → `<project_root>/.qwen/vdm-plugins.json`
4. Else create `<project_root>/.claude/` and write to `<project_root>/.claude/vdm-plugins.json`

### Patching rules

1. Read the file (if missing, start with `{}`).
2. Modify only the `git-guard` key — preserve `learn`, `changelog`, `docs-sync` verbatim.
3. For `reset`, delete the `git-guard` key (do not leave `"git-guard": {}`).
4. Use the Edit/Write tool — **do not** invoke `jq`; users may not have it.
5. Final file must be valid JSON, 2-space indent, trailing newline.

## Blocked Operations

| Operation | Reason |
|-----------|--------|
| `git commit` | Modifies history |
| `git push` | Affects remote |
| `git stash`, `git reset --hard`, `git checkout -- .`, `git restore .` | Only while another live session works in the same tree — see below |

### Why only these two

The list is not "dangerous git operations". `git update-ref` moves refs,
`git branch -D` loses work, `git rebase` rewrites it — none of them are here,
deliberately, and `git reset --hard` is stopped only for a neighbour's sake.

What the list actually covers is **the operation the assistant is already being
pushed toward by its own instructions.** The `UserPromptSubmit` reminder asks it
to prepare a commit on every single turn; that is a standing pressure, and a
standing pressure is what earns a hard stop. Nothing pushes the assistant to run
`reset --hard`, and when it does run one it is usually because the work needs it.
Blocking there would add friction with no force to balance.

So the criterion for ever extending this list is not "could this lose work?" but
**"is something already pushing the assistant to do it?"** — which is why the
matcher reads a subcommand rather than a string prefix (v2.7.2): `git commit-tree`
writes an object and moves no ref, so it never belonged here, while `update-ref`,
which does move refs, was never on the list at all. The old `\b` boundary had
them exactly backwards.

### Another session in the same tree

Several sessions of one project share a checkout, and none sees what the others have not committed. So a command that
takes **the whole tree** is refused while another live session of this machine stands in it: `git stash` in every form but
`list`, `show`, `pop` and `apply`, `git reset --hard`, and `git checkout` / `git restore` of `.`, `:/` or the root. Alone in the
tree, nothing changes: they pass. So does a reset of files by name, and any of them in another worktree or repository.

The refusal names the session and what to do instead: `git show HEAD:<path>` into a scratch file, a copy of your own change
and `git checkout -- <path>` for files only you changed, or `git worktree add --detach <scratch>/<name> HEAD` for a clean tree.
A directory the guard cannot read from the command (`cd "$X"`) counts as this session's own: write the path literally. It is
a net, not a proof that nobody is there: a session on another machine, or one started elsewhere that writes here, is not
seen. `git-guard.assistant` does not lift it.

### What this guard is — and is not

It is a **discipline**, not a boundary. The rule lived in the prompt first, proved
unreliable there, and moved up to a hook, which makes it markedly harder to forget.
It does not make it impossible to circumvent: the matcher inspects the command
string, so any commit reached indirectly — through a script, a wrapper, a test
harness — passes without being seen. And it holds only if the hook finishes: a
hook the harness cancels at its `timeout` does not block the call, it lets it
through. On a machine under heavy load a 0.2 s guard has been cancelled at a 5 s
ceiling, which is why the hook is registered with 60 s, and only on the tools that
hand a command to a shell — `Bash` and `Monitor`. A commit sent through `Monitor`
is the same string by another door, so the guard reads it the same way; a tool it
does not read is not a loophole to use, it is one more reason the guard is a
discipline.

The command is read the way the shell reads it. **Text in single quotes runs nothing**, so `printf '…' >> letter.md`
may carry the push command in backquotes. That holds only when every command of the call is known to take text for data:
`printf`, `echo`, `cat`, `grep`, `intercom.sh`, beside `cd`, `ls`, `head`, `tail`, `cut` and the like, and it writes only to
`.md`, `.txt` or `.log` files. Any other
program in the call, a variable set under a name longer than a letter (`FILE`, `OUT`, `DIR`, `BODY`, `MSG` are fine), or
anywhere in it a `$` other than `$v`, `${v}`, `$?`, or an unquoted bracket of any kind, `*`, `?`, and the text is read as if it
ran. In double quotes and in a heredoc with a bare delimiter it does run (write `<<'EOF'`). Refused on plain text: put it in
a file with the editing tool.

That is stated plainly rather than left to be discovered, because the discovery is
cheap and the false impression is expensive. And it follows from something more
general: **any exemption the assistant can trigger is not a control.** The
assistant composes the whole command line and the whole environment, so no
env-var escape or path-based carve-out would preserve the guard while making it
convenient — there is nothing at this layer the assistant cannot fabricate.

The practical consequence is a rule about intent, not mechanism. When the guard
fires and you need a real commit to verify something — testing this helper, for
instance — **write it as a self-contained script under a `references/` directory
and hand the user the line to run it.** Do not repackage the command to slip past
the matcher. The cost of the honest path is one round-trip; the cost of the habit
is the guard. If the user explicitly asks you to run such a script, running it is
following their instruction, not routing around their guard — the distinction is
whose decision it was.

## A project that grants commit or push

A project may let the assistant commit or push itself. The grant is one key, named project by project at the
user's word, never inferred: `git-guard.assistant` in `.claude/vdm-plugins.json` — `["commit"]`, `["push"]` or
`["commit", "push"]` (one of the two as a plain string works too).

```json
{ "git-guard": { "assistant": ["commit", "push"] } }
```

- **Read from the committed file, never the working tree.** The hook, the reminder and the helper all ask
  `git-guard-prepare --grant`, which reads `HEAD:<config path>`. An edit nobody committed grants nothing. No
  `jq`, no file in `HEAD`, a value that is neither word — no grant, and everything works as it always did.
- **The grant changes only by the user's run.** Write the key when the user asks for it, then prepare the commit
  as usual: a commit whose index changes vdm-plugins.json at all — `.claude/` or `.qwen/`, any key — is always
  handed off as a line, even where commit is granted. The grant takes effect once the user runs that line.
- **Commit, granted:** stage the block and run `git-guard-prepare '<subject>' -- <files>`. The helper builds the
  same line, with every check in it, runs it itself, prints `committed <sha> <subject>`, the commit's paths and git's
  output, and leaves no line to hand off. **The list is required.** The index is shared by every session of the work
  tree and does not say who staged what; without a list the prep committed the neighbours' files too (three commits in
  one project, 2026-11-23 and 11-24). So it refuses and shows what is staged. Name what this session staged, never the
  whole list copied; a path you do not know stays out and stays staged. A path untracked with `git rm --cached` is
  named like any other. A merge or a cherry-pick takes the whole index, and says so: read what is staged, then
  `git-guard-prepare --whole-index '<subject>'`. A raw `git commit` stays blocked: the hook sends it back to the prep. If the commit fails (a hook, a
  check), the helper prints why, retires the line and exits 1: fix it and prepare again. If it says `committed …
  ⚠ without <path>`, the commit is right and that path equals HEAD: go on, and look for the edit if you meant one. If it prints SWEPT IN or
  NOT COMMITTED, stop, show the user `git show --stat`, and make no commit of your own in this session until they
  say so. Never `--no-verify`. While it runs the line, the helper marks it with its pid (`.running`), and
  `--pending` and the reminder do not name it as waiting: hand nothing off while the prep is still running. In a project whose pre-commit hook is slow, give the prep's Bash call a long
  timeout or run it in the background. The output comes when the commit is over, the outcome first: `committed …`,
  `✗ nothing committed`, or `⚠ committed …, but it is not what was prepared`, and a bad outcome names the file with
  the whole output. So `| head` or `| tail` cuts neither the commit nor what became of it; read the rest whenever the
  outcome is not a plain `committed`. A prep started while another is committing is told so and refused: wait.
- **Push, granted:** a plain `git push [remote] [branch]` run as its own command goes through the hook. What it
  may carry is a list of what is allowed, because git takes any unambiguous prefix of a long option (`--forc` is
  `--force`): options only from `-u`/`--set-upstream`, `--tags`, `--follow-tags`, `-q`, `-v`, `-n`/`--dry-run`,
  `--atomic`, `--porcelain`, `--progress`; a remote configured in the repository, by name — not a URL, not a path;
  refspecs without `+`, without a leading `:` and without patterns. The push is the **only** command of the call:
  nothing before it, after it, piped beside it or redirected — whatever runs there runs after the hook read the
  repository (`git config remote.x.mirror true && git push`). Refused too: `git -C` in front, a push inside
  `bash -c` or `$( )`, `GIT_DIR` / `GIT_WORK_TREE` / `GIT_CONFIG_*` in the environment, and any push from a
  repository whose config sets `remote.<x>.mirror` or a `+` push refspec — there even a plain push forces. Push once the commits of the block are in, and not for notes alone into a branch under review.
- **No remote, no push.** Where `git remote` is empty the commits stay local: do not push, and hand the user no
  `git push`. The reminder says so there. A branch with no upstream is another matter: git's own answer names the
  command (`git push --set-upstream <remote> <branch>`), and a granted push may carry it.
- **Not over `ssh`.** The grant is read from the repository of the session, and the hook cannot see the one on the
  other machine. So `ssh <host> 'git commit …'` and `ssh <host> 'git push'` are refused with or without a grant, and so
  is a short call run there. Commit and push from the machine the session runs on; if the repository is not on it, hand
  the user the command and name the machine. Reading over ssh (`git status`, `log`, `diff`, `ls-remote`, `fetch`) passes.
- **Nothing marks the commit as the assistant's** — the author and the committer stay what git is configured with
  (decided with the user: docs/tasks/git-commit-privilege in the plugin repository, DL #2).

Where nothing is granted, everything below holds as written.

## Auto-prep workflow

When the assistant has finished work that warrants a commit — implementation done, type-check / tests passing where applicable — **prepare the commit and hand off a single command**, without waiting for verbal "go ahead." Do not stop at "should I commit?" — the user can decline by simply not running the command.

**Notes alone are no commit.** The assistant's own working record — a crystal's files (the workitem, its `references/`) and its memory in `.claude/memory/` — is on disk the moment it is written, and the next session reads it from there. It rides with a commit of this session that carries work and that you can name, or with the session's last one (`/vdm:wrap` → one commit, at the end). Another session's commit does not take it: a commit takes only the paths it names. A line of notes alone is prepared only when the user asks for it. The `UserPromptSubmit` reminder knows the difference: on a tree where only notes changed it says nothing. A long-lived doc — `docs/llm/`, a synthesis document — is not a note: it is part of the work it documents.

**Where commit is granted, the session's last commit is yours to make.** Notes this session wrote that no commit of it carried go alone before it ends — an intercom session's before `close`, which names them and the call (`git add -- <paths>` and `git-guard-prepare '<subject>' -- <paths>`). **A note someone left without a commit is committed as it is, first.** The session start names notes untouched for a day with no commit: their sessions have ended, and no commit of theirs will come. Commit them apart, as they are, before you write into them — the helper commits where the project grants it, and prints the line for the user where it does not. Field case (the machines agent, 2026-12-17): 142 lines in two crystals waited up to 20 days, left by ten sessions, nine of them intercom sessions that ended with «the main session will commit»; three later sessions committed their own work and left their new lines in those files beside the others'.

**A push is the user's, and never for notes alone** — unless the project grants push (see above). The hand-off is a commit line; offering `git push` beside it is a second proposal. Every push to the branch of an open merge request reruns its pipeline and shows the reviewer one more commit, so notes alone are never pushed there except at the user's word. Field case (a project, 2026-10-22): a crystal in the branch of a merge request under review took three of its four commits, each pushed on its own; the owner asked why so many commits and pushes.

### Steps

1. **Stage explicit files.** `git add <file1> <file2> ...`. Never `git add -A`. Never `git add .`. Untracked files belonging to other tasks must stay unstaged; report them separately under "not staged (other tickets)" so the user knows they exist. Then read `git diff --cached -- <those files>` in full (see [A file someone else staged](#a-file-someone-else-staged-is-not-yours-to-edit)).

2. **Compose the subject** in the project's commit format. The PreToolUse hook would emit format rules if `git commit` were attempted directly — prefer that source. Otherwise infer from session context: a `## Commit Message Format` section in the project's AI-context file (CLAUDE.md, QWEN.md, AGENTS.md, GEMINI.md — whichever harness the project uses), or in `CONTRIBUTING.md` / `README.md`; failing those, `commitlint*`, `.gitmessage*`, or recent `git log` patterns. **Match the local style: if recent commits are subject-only single-line, do not write a body** — the body, if any, belongs in `PROJECT_CHANGELOG.md` or equivalent. Only fall through to the [default table](#default-fallback-table-when-nothing-else-detected) when nothing else is detected.

3. **Write the message via the helper.** The harness puts the plugin's `git-guard-prepare` on your PATH; where it did not, see [`command not found`](#command-not-found):

       git-guard-prepare '[+] Add foo helper' -- <files>

   **The subject stands in single quotes.** In double ones the shell runs what is in backquotes and expands `$…` before the helper sees the subject: `"… $20"` arrives as `… ` or `… 0`, and nothing tells the helper. A subject with an apostrophe goes on stdin, and so does one that names a git command in backquotes, which the hook stops even in single quotes:

       git-guard-prepare - -- <files> <<'EOF'
       [-] guard: don't stop at `git commit` in a subject
       EOF

   Name the files this session staged. Without a list the line takes the whole index as it is, with whatever a
   neighbour staged or a sync tool brought from the other machine; the paths then stand in the line, and nobody reads
   them if the output is cut. **Every path named has to have something to commit.** One that equals HEAD is refused by
   name, and nothing is prepared or committed: if you did change it, the edit is not on disk, so look before you go on;
   otherwise drop it from the list. A deletion, a rename, a mode and a new file are changes; a directory is refused
   when nothing under it changed. A merge's list is not asked. Where the project grants commit, the list is required: `git-guard-prepare '<subject>' -- <files>` (see [A project that grants commit or push](#a-project-that-grants-commit-or-push)).

   **Git has to know who signs.** Where `git commit` would fail with "Author identity unknown" — a new repository on a machine with `user.useconfigonly` — the helper refuses first, `--check` and `--supersede` included, and prints the two `git config` commands for this repository. The name and address are the user's to give: ask, and never take them from another repository or from the git log.

   It writes the message to a per-prep file under `${XDG_STATE_HOME:-~/.local/state}/vdm-git` (see [Where the files live](#where-the-files-live)) and prints a single-line `git commit -F <path> -- <paths>` command on stdout, followed by its short call as a second line, a shell comment: `# short call: sh <script>` (see [The short call](#the-short-call)). The line runs in a subshell that first changes into the directory its paths are named from (`( cd '<dir>' || exit 1; … )`), so it commits where it was prepared from whatever directory it is run, and leaves the user's shell where it stood. Inside, it opens with a check that its message file still exists (`[ -f <path> ] || { echo …; false; } &&`) and then, in the pathspec forms, a check that the listed paths still match the index (`{ git --no-pager … diff --stat --exit-code -- <paths> >&2 || …; } &&`). Capture it and hand it off **verbatim** — the explicit pathspec is the point (see [Why the pathspec](#why-the-pathspec-is-not-optional)), the first check is what stops a dead line before any hook runs (see [A line that is still waiting](#a-line-that-is-still-waiting)), and the second stops an edit nobody staged; a third stops what someone else staged since (see [A file someone else staged](#a-file-someone-else-staged-is-not-yours-to-edit)).

   A message with a body goes the same way: the subject, an empty line, the body.

   **One line per finished block.** Don't prepare while the user is still discussing the work or busy with a step of their own — a letter to send, a reply to wait for. A line handed off stands: edits to the paths it names ride with it once you `git add` them, new files go with the next commit. While it waits, the helper refuses to prepare again and deletes nothing (see [A line that is still waiting](#a-line-that-is-still-waiting)); then hand off nothing new.

   **Superseding kills the earlier line — yours, not a neighbour's.** `git-guard-prepare --supersede '<subject>'` is for a line the user reported failed, or a block that changed in substance. It deletes the earlier line's message file, so that command fails instead of committing a message that has since been revised (see [Superseding a prepared line](#superseding-a-prepared-line)). The helper then reports `a prepared command for this branch was never run`; say so on hand-off: the user still has the dead line in their scrollback.

   **To look again, `--check` — never `--supersede`.** `git-guard-prepare --check [-- <path>...]` runs the checks a prep makes and prints what a prep prints — the documents left behind in full, with no `+N more` — but writes nothing and leaves a waiting line as handed off; the exit is the prep's (0, or 1 where it would refuse). Without paths it checks the waiting line's, or the index when none waits. Field case (the machines agent, 2026-10-25): it re-ran `--supersede` with a dummy message to see the warnings again, prepared a line «x» and killed the one the owner held.

4. **Hand off to the user.** Your end-of-work message should contain:
   - what was staged (file list);
   - what is intentionally not staged (other tickets);
   - **the commit message itself** as a quoted preview, so the user can review it without opening the file;
   - the one-line command from step 3, **as inline code** (single backticks) on its own line — never inside a fenced code block, never inside a heredoc.

   Write the full path verbatim — never abbreviate it with `…` or `~/.local/state/...` in your narration. The path is long (`/Users/<you>/.local/state/vdm-git/<session>/<repo>-<branch>-commit-<token>.txt`) and that is fine; the user copies the command line, they don't retype it.

5. **While it waits, end every turn with its short call.** Besides the line, the helper keeps the same commit as a short call, `sh ~/.local/state/vdm-git/sh/<token>.run-on-<machine>.sh` (see [The short call](#the-short-call)), and prints it as the second line of its output. Hand off the full line first. On every later turn until the user runs it, end the turn with the short call, as inline code on its own line. The reminder names it at the start of each such turn, and `git-guard-prepare --pending` prints it. Take the call only from those three — the prep's second line, the reminder, `--pending` — and never build its name or pick a file from `sh/`: the directory holds the calls of every project on the machine. Field cases (2026-11-17): a name built from the message file's gave the owner "No such file"; the newest file in `sh/` was another project's commit.

   **The end of the turn checks it.** A `Stop` hook reads your answer and compares every commit line or short call in it with the line waiting in this session and repository — a line is known by its prep's token, `<epoch>-<pid>`, in its message file's name and its script's alike. One that is not that line — another project's, another session's, one already run, or any line while nothing waits because the prep refused — is named back to you with what its record says and the right one, and the turn goes on: say the right line to the user right under the wrong one. Naming a line only to call it void is fine; leave its command out, so it cannot be copied.

   **Another session's line, passed on to the user.** A session without the grant may send its line to the project's HQ, which gives it to the user. The hook lets it pass while it is alive and your words name its repository — the directory, the project or the path; the command's own text does not count, nor does the name of the repository you stand in — or, for a line of another machine, that machine: `.run-on-<machine>.sh`, `ssh <machine> '…'`. A dead one is named back with what became of it; a new one comes from the session that prepared it. Your copy does not learn that the line was replaced after you answered, so naming the tab of that session is safer still.

   **A line prepared elsewhere is still yours.** A session prepares in a neighbouring repository or in a worktree (`cd '<there>' && git add … && git-guard-prepare …`). Whether that line waits is asked where it was prepared, so the `Stop` hook passes it, and `--pending` and the reminder name it with where it waits ("…, in <its top>") when nothing waits where the session stands. Prepare nothing new for it in the session's own repository. Field cases: vdx, 2026-11-21, twice: a line prepared in a neighbouring repository was called another project's, with advice to prepare again. A product agent, 2026-11-27, three times: the same for a line prepared in a worktree under `.claude/worktrees/`.

   Example:

   > Implementation done. Type-check passes.
   >
   > Staged: `src/auth.ts`, `tests/auth.test.ts`
   > Not staged (other ticket): `notes/scratch.md`
   >
   > Message:
   > > [+] Add token expiry handling
   >
   > `git commit -F /home/me/.local/state/vdm-git/product-feat-auth-commit-1757520411-48213.txt -- 'src/auth.ts' 'tests/auth.test.ts'`

5. **Do not execute the commit yourself.** The user runs the command (or aborts) — the gate is theirs.

### Forbidden framings

The user installed git-guard knowingly. Announcing the gate is pure noise. Never emit any variant of:

- "git-guard blocks me from committing"
- "say 'commit' and I will prepare a commit"
- "I cannot commit because git-guard is active"
- "Permission to commit?"

If work is done, prepare. If work is not done, finish it. There is no third state.

### Why the pathspec is not optional

The index is shared per-repository, but the command is written by the assistant
and run by the human some time later. With several sessions or agents in one
repo, a neighbour can stage its own files in that gap — and a bare
`git commit -F <msg>` commits whatever is in the index *at run time*, not what
you staged. Field report (`command-center`, 2026-08-25): agent A staged six
files and handed off; agent B staged `gaps/INDEX.md`; the command committed
both, and the user could not run it without unpicking the index by hand.

The explicit pathspec makes the emitted command self-contained: what it commits
is decided when it is written. That is the whole point — so hand the line off
verbatim and never trim the tail.

**What it costs, and why the helper sometimes refuses.** `git commit -- <paths>`
commits the *working tree* version of those paths, not the staged one, and the
staged version is then gone rather than left behind in the index. For a
`git add -p` partial stage that is silent data loss. So `git-guard-prepare`
checks `git diff --name-only -- <paths>` at prep time and exits 1 when the two
differ, rather than emitting either form: the pathspec form would lose the
staged hunks, and falling back to the bare form would resurrect the defect
above. Both degradations are silent; the refusal is loud and is fixed by one
`git add` (or `git checkout --`). Do not work around it.

**Untracking with `git rm --cached`, a merge or a cherry-pick — the lines without a pathspec.** A file
removed from the index but still on disk (a directory just added to
`.gitignore`) cannot be committed by pathspec: git takes the listed path from the
working tree and commits the file back, and the staged removal is dropped
without a word. The worktree check above does not see it — `git diff` lists no
file the index no longer holds. Field case: executor, 2026-10-04, four files put
back into git. So when the prepared paths hold such an untracking, the helper
prints `git commit -F <msg>` **with no paths** and says why on stderr — but only
when the index holds nothing but this commit's paths. Anything else staged, it
refuses and names it: a pathspec would put the files back, a whole-index commit
would take the rest. A plain `git rm` (file gone from disk) keeps the pathspec.

The same holds while `MERGE_HEAD` or `CHERRY_PICK_HEAD` stands (a merge, a
cherry-pick, a step of a rebase): git refuses a partial commit then — "cannot do
a partial commit during a merge" — and the commit takes the whole index, merge
results included. Field case (vorobyev.name, 2026-10-24): after
`merge --no-ff --no-commit` the helper printed a pathspec line over the whole
index, which git would have refused; the session had to hand off its own line
with `-i`. Now the helper prints the line without paths when the index holds
nothing but the listed paths, and refuses with the extra paths named otherwise —
a list that leaves out part of a merge's index cannot be committed. With no
explicit list the index is the list, merge results and all.

A line without a pathspec checks, when it runs, that the index is still the one
the prep saw (`git diff --cached --stat --exit-code <tree>` against the tree
written at the prep): anything staged in between is named, and nothing is
committed. Hand the line off verbatim as always; a line without `--` is correct
here.

**Syncthing conflict copies inside `.git`.** When a repository is synced between
machines together with its `.git`, and both machines write the same file there,
one version stays and the other lies beside it as `*.sync-conflict-*`. Nothing
announces it: a copy of a branch ref can hold a commit that has dropped out of
the branch, a copy of the index means the live index lost an update. The helper
refuses while any such copy exists (outside `objects/`), and names each one. For
a copy of a branch ref it names the commit and says whether it is in the branch;
a commit that is not is a dropped commit — bring it back (`git cherry-pick`)
before a new commit lands on top of it. For a copy of the index: compare
`git status` with what was staged, fix the entry, delete the copy. Then prepare
again. Field cases and the owner's decision: vdx, 2026-09-30.

**A Syncthing conflict copy beside a file of the commit.** Two sessions on two machines
edit one file within minutes; one version stays, the other lies beside it as
`<stem>.sync-conflict-<date>-<time>-<device><ext>`, and nothing announces it. The one
that stayed may stand on an older base: committed, it undoes entries of HEAD and loses
the other session's work (field cases, 2026-10-30 and 11-11, the second one pushed).
The prep and `--check` refuse while such a copy lies beside a file the commit takes — a
deleted file, a rename's old name and a listed file with nothing staged included — and
name the file and its copy. A copy beside a file the commit does not touch stops nothing.

- Bring three versions together in the file: `git show HEAD:<path>`, the file as it is,
  the copy. Look at `git log` and at who else works in the tree: the other edit has an author.
- **Delete the copy only after that.** It may be the only one left of somebody's work.
  Then `git add` the file and prepare again.
- `--supersede` does not get past it, and the line that waits is not touched. A waiting
  line does not look for a copy that comes later: `git-guard-prepare --check` does.

**`git add` says `.git/index.lock` exists.** Git advises removing the file. In a
repository synced with its `.git` the lock may have come from the other machine, where
git is at work. Look for a git process here (`pgrep -fl git`) and ask what the other
machine is doing before you remove it; a lock that goes by itself in a minute was live.

**A commit that dropped out of the branch.** Both machines commit on one parent;
minutes later the sync tool keeps one branch ref and lays the other beside it, and
that commit is no longer in the branch. In two field cases (echelon, 2026-11-03 and
11-05) the copy came 8.5 and 17 minutes after the commits, so a check right after
`git commit` says "in the branch" and is right. Three places name it later:

- **The reminder, on every prompt while a copy of a branch ref lies in `.git`**, in
  any session, with or without a line on record: the commit, `git cherry-pick`, and
  the copy to delete. Do it before any new commit and tell the user in one line;
  look at `git log` first, another session may be at it. `git-guard-prepare
  --ref-copies` prints the same. Delete a copy only when its commit is in the branch.
- **`--pending` (exit 6), the reminder and `--verify-last`** tell a line that was
  never run from one whose commit is outside the branch. Such a line is not repeated
  and not run again: bring the commit back. The short call records the commit it
  made, so this holds after the copy was removed by hand; the full line records
  nothing, and once the copy is gone it reads as waiting again.
- **The line itself, when it runs:** a copy that came while it waited stops it. It
  names the copy and commits nothing. Deal with the copy; the same line then runs.

**A branch that arrived before its commit.** Syncthing carries `.git` file by
file, so a commit made on the other machine can land as its branch ref first and
as its object minutes later (executor, 2026-10-01: about fifteen). In
between, HEAD names a commit this repository does not have, and nothing about
the branch can be judged. The helper refuses with the commit's id and the check
that tells when it is here — `git cat-file -e <sha>` — and says how many
conflict copies wait for the next run. The branch is not gone and nothing is
lost: do not recreate it, do not reset it; wait, then prepare again. The same
holds for a conflict copy of another branch whose live ref is ahead of its
object — the helper says so instead of calling that branch gone.

**Files Syncthing is still bringing.** The two checks above see what Syncthing
already did. Before preparing, the helper also asks what it is still doing:
whether the other machine changed a file of this commit and its version has not
arrived. It asks the machine's own command, `syncthing-caught-up --fast <files>`,
once — about a third of a second. Changes coming: it refuses and names the
files; wait, then prepare again — a commit now races the other version, and
Syncthing would overwrite the file or lay a conflict copy. Syncthing cannot tell
(it does not answer, the folder is paused): the line is prepared with a warning,
and it is not a "caught up". An edit of this machine it has not scanned yet, or
that no peer has yet, is not a change coming: nothing is said. A file outside Syncthing, or a machine without the
command, is not asked about. `GIT_GUARD_SYNC_CHECK=off` switches the check off.

**A step before the commit, where the machine has one.** Two commits on one
parent, one from each machine, are not merged by Syncthing: one drops out of the
branch. Where a hook is assigned to the git event `pre-commit-line`
(`hook.<name>.event = pre-commit-line` in git config; on the owner's machines the
vdx profile writes it), the line runs it right after its message-file check and
before its drift check and the commit — `git hook run --allow-unknown-hook-name
--ignore-missing pre-commit-line &&` — and the hook waits for the other machine's
tip of the branch. With no hook assigned the line is as it always was. A line that
stops at the step has committed nothing, and the hook printed why: tell the user
what it said; once that is resolved, the same line is still the one to run. A
line without a pathspec that stops at its index check right after the step was
made on the tip that has just moved: prepare it again with `--supersede`.

**Committing a subset.** When you want fewer paths than are staged, name them:

    git-guard-prepare '[+] Add foo helper' -- src/foo.ts

Without an explicit list the helper snapshots the index with
`git diff --cached --name-only -z --no-renames`. `--no-renames` is load-bearing:
git reports a `git mv` as a single rename entry naming only the destination, and
a commit built from that list records the addition without the deletion, leaving
the old path in the tree.

### A file someone else staged is not yours to edit

The pathspec closes one direction: a neighbour's files do not ride into your
commit. The other direction it opens. A pathspec commit takes its paths from the
working tree when it runs, so an edit you make to a file another session has
staged — or named in a line still waiting — goes into *its* commit, under *its*
message. Field report (`echelon`, 2026-10-07): four lines edited in a file the
dashboard session held in its index went out in that session's commit. Its review
of the change had been clean: the edit landed between the review and its
`git add`. Where the checkout and `.git` are shared between machines by a sync
tool, the neighbour may be a session on the other machine.

- **Before editing a tracked file, look at its index state:**
  `git status --short -- <file>`. Staged (`M `, `MM`, `A `) and not by you — leave
  the file until the neighbour's commit lands. Keep your change in the scratchpad
  and apply it after.
- **Committing yourself, read the full `git diff --cached -- <paths>` after
  `git add`, right before `git-guard-prepare`** — not a review made earlier. What
  a neighbour slipped in between shows there and nowhere else.

The gap after the prep is held by the line itself. The helper refuses to prepare
while index and worktree differ on the paths, and the pathspec forms repeat that
refusal when they run: a listed path whose worktree no longer matches the index
is named, and nothing is committed —
`git-guard: the paths above changed after they were staged; nothing committed`.
Field case (the machines agent, 2026-10-24, its third): a parallel session appended to
`CLAUDE.md` and the changelog a waiting line named; the commit took both and was
pushed, and in that repository a push is the deploy.

- **When the user reports that refusal, read `git diff -- <the named paths>`.**
  Your own edit made after the prep → `git add` it; the same line then runs, with
  the edit. Someone else's → it is not yours to stage: leave the line waiting
  until the neighbour's commit lands, or supersede it without that path.
- **A staged edit is told apart by who ran `git add`.** The index holds content,
  not its author, so the plugin's hook watches this session's own Bash calls: what
  they stage in the line's paths rides with the line, as before, and you do nothing
  for it. What anything else staged there — a neighbouring session, the user's
  IDE — stops the line: `git-guard: staged by something other than this session
  after the line was prepared (above); nothing committed`, the paths above it. Read
  `git diff --cached -- <path>`: yours, staged by a script or a background command
  the hook could not read, or the user's for this commit → `git add <path>` as a
  call of its own, and the same line runs; a neighbour's → leave the line until
  their commit lands (then the path no longer differs from HEAD and does not stop
  it), or supersede it without that path. Field case (an agent's vault,
  2026-11-04): a neighbour's changelog entry went out under another session's
  message.

### The detector: did the commit match what was prepared?

Every prep records the paths it intended to commit. The **next** prep — and
`git-guard-prepare --verify-last` on demand — compares that intent against what
the commit actually contains, and complains on stderr when they differ:

- **SWEPT IN** — a path in the commit that the prepared command never named.
  Always wrong: something wrote to the index or the tree between prepare and
  commit.
- **NOT COMMITTED** — a named path absent from the commit, whose change is still
  in the index or on disk. When the commit is empty it is reported as such. A
  path that equals HEAD by then is no mismatch: one ⚠ line names it (*not in the
  commit, and equal to HEAD*), and nothing has to stop. The prep refuses such a
  path beforehand, so this is one that lost its change on the way.
- **NOT UNTRACKED** — a path prepared to leave git (`git rm --cached`) that the
  commit still tracks, typically because it was staged back in between.
- **CHANGED SINCE PREP** — a path committed with other content than was staged
  when the line was prepared, while HEAD moved in between. A pathspec line takes
  its paths from disk when it runs: a line run late, after another session
  committed and rewrote the same files, commits that work under its own message
  (field case 2026-10-05; the names matched, so only the content shows it). Your
  own edits made after the prep ride along by design ([A line that is still
  waiting](#a-line-that-is-still-waiting)); another session's work does not. With
  HEAD unchanged a different
  blob is what a formatting pre-commit hook produces, and that is not reported.

If you see this output, **stop and look at the commit** before building on it:
`git show --stat <sha>`. Do not re-run the prepare and carry on.

It is not a git hook, and that is deliberate. A measurement across 12
repositories found git hooks wired in exactly one, so a check living in a
`post-commit` hook is a check that never runs. Inside the helper it runs
wherever the helper runs, with nothing to install. Anyone who wants the report
immediately rather than at the next prep can call `--verify-last` from their own
`post-commit` hook.

The prep's commit is found by its **message**, among the commits made on top of
the HEAD it was prepared against — not by "HEAD moved by one". So a neighbouring
session's commit landing in between neither hides yours from the audit nor gets
audited against your intent, and it does not make your unrun line look consumed.
A line prepared before the repository's first commit has no HEAD on record: its
commit is looked for among those made since the prep, and compared with the empty
tree when it is the first. If somebody else made the first commit, the line waits.

The check fails open — an amend, a rebase onto something else, a reset, an
unreadable sidecar all produce silence. A detector that fires on ordinary git
usage gets ignored, and an ignored detector is worse than none.

Called by name, `--verify-last` states which of four things happened: `✓ <sha>
matches what was prepared` or `nothing to verify` (with why — not committed yet,
history rewritten, nothing on record) on stdout; the mismatch report, or a commit
that is outside the branch with the way back, on stderr. Silence would read the
same for all.

### Superseding a prepared line

A prepared line lives in the user's terminal scrollback, and scrollback does not
expire. Field report (`executor`, 2026-09-09): a line was prepared, the owner
sent corrections instead of running it, a second line was prepared — and the
first, still valid, was the one that ran. The commit went out carrying the
superseded message and needed an `--amend` to fix. The same session left
**nineteen** live message files in one `TMPDIR`, every one of them runnable.

So each prep now takes a name that is never issued twice **and** deletes the
previous prep's files. Both halves are needed: reusable names let an old line be
re-pointed at a newer message, and unique names alone leave every superseded line
runnable forever. Together the stale line stops on its own check — `git-guard:
this line is void` — a visible failure instead of a quiet wrong commit.

What this asks of you:

- Supersede only on purpose, with `--supersede` (next section says when).
- When the helper prints `⚠ a prepared command for this branch was never run`,
  **tell the user the earlier line is void** as you hand off the new one. They
  cannot see which of two lines in their scrollback is current; you can.
- Prepare **once per turn** and wait. Preparing twice before the user has run
  anything is what produces two lines side by side in the first place.

**The unit is a session, not the branch.** Trios live under
`<state>/<session>/` when the harness names its session
(`CLAUDE_CODE_SESSION_ID`), so two sessions on one repo and branch never touch
each other's lines. Until vdm-git 2.15.0 the unit was the branch. Field report
(`executor`, 2026-09-12, three sessions on trunk as a standing practice):
session B's prep deleted A's pending line three times in an hour; A's user found
out from git's `could not read log file` after pasting, and the "never run"
warning went to B, who had nothing to do with it.

Without a session id — a human running the helper at a terminal, or a harness
that exports none — the scope falls back to the repo and branch, as before. Not
`$PPID`: the helper's parent is the shell of one tool call, a new one each time,
so every prep would become its own scope and superseding would silently stop.

### A line that is still waiting

Superseding was once what every second prep did, and a notice after it said the
earlier line "was never run". Two field reports showed the cost. A session
interviewing the owner prepared four lines for one batch and none was run
(`executor`, 2026-10-03; the owner: the answers are still coming, a commit now
is wasted work). Another prepared about sixteen, seven were run, each extra one
after a note added to a crystal — two of them while the owner was still sending
a letter that would itself bring edits back (`echelon`, 2026-10-06). An unrun
line usually means the user is not done, not that the line is wrong. And the
notice came after the deletion: it reported each dead line and prevented none.

So while a line of this session has not been run, the helper refuses to prepare
again, deletes nothing, and says when and what was prepared. What that asks of
you:

- **Hand off nothing new.** Edits to the paths the waiting line names ride with
  it once staged — `git add` them; an unstaged one stops the line when it runs
  (see [A file someone else staged](#a-file-someone-else-staged-is-not-yours-to-edit)).
  New files go with the next commit.
- **Supersede when the line cannot stand:** the user reported it failed
  (pre-commit refused it — nothing on disk tells the helper that, the
  conversation does), or the block changed in substance (the message is no
  longer true, a file joins it, the user sent corrections). Then
  `git-guard-prepare --supersede '<subject>' [-- <path>...]`, and say the earlier
  line is void.
- **Withdraw it when it is not to be run at all:** the user said not now, or
  another session leads this step. `git-guard-prepare --withdraw '<reason>'`
  retires the line and prepares nothing; the full line and the short call then
  answer with the reason, and what is staged stays staged. Tell the user in one
  line that it is void, and why. Never to quiet the reminder: an unrun line
  usually means the user is not done. Another session's line stays that
  session's to withdraw.
- **Look without replacing it:** `git-guard-prepare --check` runs the prep's
  checks on the waiting line's paths and writes nothing.
- **A line with nothing left to commit is void, and says so once.** Another
  commit may take its paths under another message (a neighbouring session's,
  the user's own from the IDE). The user may also carry the staged block to a
  new branch with `git switch -c` and commit it there. The helper finds a line's
  own commit by its message, so it recognises neither. When, on every path the
  line names, the index equals HEAD and the work tree equals the index, the line
  cannot commit anything. `--pending` then retires it with its reason and exits
  5 once, and the reminder says so. The reason says either that what it
  prepared is already in HEAD, naming the commit that last changed those paths,
  or that the content is not in HEAD. Tell the user in one line that the line is
  no longer needed and why. Prepare it again only if its change is not in HEAD
  and is still wanted. A line whose edits sit in `git stash` is retired the same
  way, with the same reason. Field case (vdx, 2026-11-28): another session
  committed a line's eight paths, and for six days `--pending` kept naming the
  line and the reminder asked to end every turn with it.

A dead line still gets run — from the scrollback, by a mistaken paste, in a
restored session where every old line looks current. Git runs pre-commit before
it reads `-F`, so such a line used to run the project's whole pre-commit on
whatever its paths held by then, and could be stopped by a gate complaining about
another session's work (2026-10-06: version-bump, about a neighbour's unbumped
plugin). Every line now opens with a check that its message file exists — the
file exists exactly while the line is live — and a dead one stops there with
`git-guard: this line is void`. Not a HEAD check: a waiting line has to survive a
neighbour's commit.

### The short call

A line waits while the conversation moves on, and a long one gets buried. Field
case (`echelon`, 2026-10-23): a line of about 900 characters (the check, the
message path under `/var/folders/…`, fourteen paths) was handed off, the owner
then gave a new task, and when the line was due it lay hundreds of lines up. The
owner: past a hundred lines or so, pack it into a short call, and repeat that.

So every prep also writes the line into a script named by the prep's own token,
`<state>/sh/<token>.run-on-<machine>.sh`, whose call is `sh <that script>`. The prep prints the
call on stdout, after the line, as a shell comment — `# short call: sh <script>`
— so stdout pasted whole or run through `eval` does no more than the line. Not
on stderr: that stays silent after a clean prep, because the silence is how the
detector says the previous commit matched. The script holds the same line, with
the message-file check and the path list inside, and like the line it changes
into the directory the paths are named from, so the call works from anywhere. It
dies with the prep: superseded, swept after the commit. Left behind, it would
still stop at its first line.

- **Hand off the full line first**, as before: it shows what is committed.
- **Then, on every turn while it waits, end with the short call.** The
  `UserPromptSubmit` reminder looks for a waiting line of this session on every
  prompt, with no throttle. When it finds one, it names the call and says to end
  the turn with it. `git-guard-prepare --pending` prints the call (exit 0), or
  the subject alone when the line has no script (exit 3), or why a line with
  nothing left to commit is void, once, as it retires it (exit 5), or which commit
  it made when that one is outside the branch (exit 6), or nothing when no line
  waits (exit 1).
- **A line runs on the machine it was prepared on, and only there.** Its files are
  not synced. The machine stands in the script's name — the owner's name for it
  (`VDX_HOST`), else the system's — so on another machine the shell's own "No such
  file" names it. The full line says `prepared on the machine <name> and runs only
  there` and commits nothing. When you hand a line to someone who may sit at another
  machine, say which one; when they are not at it, prepare a new line where they are.
  Committing there with the same line is not offered: a commit on the second machine
  while the first works on the same tree is how a commit drops out of the branch.
  Field case (echelon, 2026-11-11): a line prepared by a session on one machine,
  passed on by a session on the other, failed twice in a day with a bare "No such
  file".
- The script lives in `<state>/sh/` (see [Where the files live](#where-the-files-live)).
  The directory must be the user's own — a real directory, not a symlink, owned
  by them, writable by nobody else — and the script the user's own regular file.
  The writer checks that before writing and the reader before naming a call: the
  check dates from `/tmp`, where a directory found later may have been made by
  someone else, and stays for `GIT_GUARD_SHORT_DIR`, which moves it (tests).
  Failing it, no short call exists and the full line stands.
- **You never run it.** The short call is a `git commit`, and the hook stops it
  in your Bash call like one, naming the move. Reading the script passes.
- **Once its commit lands, the script cannot run again** (the owner, 23.10: a
  script that removes itself once run). It puts a stub in its own place that
  prints `git-guard: this line is void — already committed as <sha>` and exits 1,
  so a second run says what became of it rather than a bare "No such file".
- **When the line fails, the script stays**, as the full line stays runnable: a
  check refused or git refused, nothing was committed, and the drift check's own
  words say to run it again after a check. Field case (a project, 2026-11-13):
  the owner ran the short call, the drift check stopped it on a neighbour's edit,
  the session staged the path, and the second run found no file. Until vdm-git
  2.28 the script removed itself whatever the outcome.
- **Cut short, it says what is true** (vdm-git 2.39.0). A closed pane, Ctrl-C or a
  timeout used to leave "already committed as `<sha>`" where nothing was committed: the
  sha was the HEAD before it (a project's HQ session, 2026-11-27). Now the script says
  "committed" only when HEAD moved during its run: `interrupted, nothing committed; the
  same call still runs`, or, when the commit was made first, `the commit was made: <sha>;
  do not run this again`. `HEAD moved to <sha> meanwhile` means somebody else committed:
  read `git log`. A stub is never named as a waiting call.

### Where the files live

Until vdm-git 2.26 the trios sat under `$TMPDIR` and the short calls under
`/tmp`. macOS cleans both by itself — files nobody touched for three days.
Field report (a project's agent, 2026-10-31): the owner held a line for five
days, waiting for something of their own; overnight the short call was gone,
and the full line said "void", which reads as "replaced". A line that waits is
state, so the files live in `${XDG_STATE_HOME:-~/.local/state}/vdm-git` (mode
700; `GIT_GUARD_STATE_DIR` moves it): not `.git` and not `~/.claude`, which the
owner's machines sync, and not a cache, which anything may clean.

- **What the OS cleaned, the helper cleans.** At every prep, another session's
  line unused for 30 days is retired as expired (`GIT_GUARD_EXPIRE_DAYS`), and
  records of a line's death that old go. A line that was run is retired as committed,
  with its sha, not as unused. An empty session directory goes after
  an hour, not at once: a neighbour's prep makes its own a moment before writing
  into it. Your own session's lines are not touched: a prep replaces them.
- **A line that dies says why.** Whatever the helper deletes leaves a one-line
  record beside it, and a stub in place of the short call prints the same line:
  replaced by a newer line, already committed as `<sha>`, nothing left to commit,
  untraceable after a rewrite of history, expired. A dead line with no record had its message file
  deleted outside git-guard, and says that — or it was run on another machine, and
  then it names the one it was prepared on.
- **A lost line is named.** When a line's record is there and its message file
  is not, `--pending` exits 4 with the reason and the reminder says to prepare
  the line again — no `--supersede` needed — and to tell the user the earlier
  one is void.

### Amending

`git commit --amend` **without** a pathspec takes the whole index — including
whatever a neighbouring session staged after your prep. That is the same defect
the pathspec exists to prevent, arriving through the one command shape that
looks too small to need it. Field report (`executor`, 2026-09-09): a foreign
staged file was swept into an amend exactly this way.

Name the paths, every time:

    git commit --amend -F <path> -- <path1> <path2>

The helper has no `--amend` mode: the detector deliberately ignores amends
(the commit the prep was made against is no longer in history), so an amend is
prepared like any other commit and `--amend` is added to the emitted line by
hand.

### Forbidden command shapes

Commits handed off as anything other than `git commit -F <path> -- <paths>` invite paste failures or wrong content. Never use:

- `git commit -m "..."` with embedded backticks, quotes, dollar signs, or multi-line subjects — these trigger zsh's `dquote cmdsubst heredoc>` continuation prompts mid-paste.
- Heredoc forms (`git commit -m "$(cat <<'EOF' ... EOF)"`) — same paste fragility.
- Markdown fenced code blocks (```` ``` ````) around the command — leading whitespace breaks copy-paste.
- Listing `git-guard-prepare` (or `git add`) in a copy-paste recipe for the user. The helper lives on the **assistant's** PATH (plugin `bin/` mounted by the harness); it is **not** on the user's shell PATH. If you put it in a numbered list of "run these in order", the user gets `zsh: command not found: git-guard-prepare`. Run `git add` and `git-guard-prepare` yourself in Bash, capture the `git commit -F <path> -- <paths>` line from stdout, and hand off only that line.

- Trimming the `-- <paths>` tail off the emitted line, or re-typing it as a bare `git commit -F <path>`. That silently re-opens the defect the pathspec exists to close: a parallel session's staged files get swept into your commit.
- Trimming the `[ -f <path> ] || { …; } &&` check off its front. Git runs pre-commit before it reads `-F`, so without the check a dead line runs the project's hooks on whatever its paths hold by then.
- Trimming the `{ git --no-pager diff … --exit-code -- <paths> … } &&` check after it. A pathspec commit takes its paths from the working tree, so without the check an edit made after the prep, and staged by nobody, goes in under this line's message.

Always emit `git commit -F <path> -- <paths>` exactly as `git-guard-prepare` printed it, presented as inline code (single backticks).

### `command not found`

In some sessions the harness has not put the plugin's `bin/` on the PATH (four field cases, 2026-11-01 … 11-23). The
helper is there all the same, in the version this session runs:

    "${CLAUDE_PLUGIN_ROOT}/bin/git-guard-prepare" '<subject>' -- <files>

The reminder and every refusal of the hook that names the helper give this path too. Take it from there, never from a
listing of the plugin cache: it holds several versions, and another one does not match the hooks of this session. Do
not build the message file and the line by hand: a line made that way has none of the helper's checks.

### Edge cases

- **Untracked files from other tickets**: list under "not staged (other tickets)" and exclude from `git add`. Never bundle multiple tickets into one commit unless the user explicitly asks.
- **Detector output on the next prep**: read it before handing anything off. It means the previous commit is not what was prepared.
- **Multiple commits in one session**: each prep gets its own message file, never a name already issued, and **deletes the previous prep's files** of this session — a superseded line fails instead of committing a stale message (see [Superseding a prepared line](#superseding-a-prepared-line)). The `.paths` and `.meta` companions always share the message file's stem, so two preps cannot cross their pairs. What this costs you: prepare one commit per turn and wait, because the second prep kills the first line whether or not the user has run it.
- **Batch commits (multiple separate commits queued from one task)**: prepare each commit *sequentially in your own turn* — `git add <files>` → `git-guard-prepare '<subject>'` → present message preview + `git commit -F <path> -- <paths>` line → wait for the user. Do **not** bundle the sequence into a numbered shell script for the user (`git add ...` / `git-guard-prepare ...` / `# commit` lines stacked together) — `git-guard-prepare` is an assistant-PATH helper, the user's shell does not see it. Only the per-commit `git commit -F <path> -- <paths>` line crosses to the user's shell.
- **No type-check available locally** (corepack/yarn not set up, missing deps): take the cheapest verification path (linter, single-file `tsc`, one test file) and report what couldn't be verified, rather than skipping verification silently.
- **Pre-commit hook fails after the user runs your command**: do not retry blindly and do not suggest `--no-verify`. Investigate, fix, re-stage, prepare a fresh message file, hand off again.
- **User explicitly says "commit"**: same flow. Don't announce the gate; don't bypass it. Prepare the file, hand off the command.

### Suggesting a project-level format declaration

If no commit-format source is detected (the hook reports `Source: fallback` or `Source: git log -30`) **and** the user signals dissatisfaction with the commit-message style ("shorter", "no body", "doesn't match our style", correcting prefix choice), suggest **once**:

> "Want me to add a `## Commit Message Format` section to your project's AI-context file (CLAUDE.md / QWEN.md / AGENTS.md / CONTRIBUTING.md, whichever this project uses) so future commits follow this style automatically?"

If they decline, drop it — don't repeat. Don't add the section unilaterally; it's project-level convention, not a fix for the current commit. Until they add one, infer style from `git log` and match it (subject-only stays subject-only; with-body stays with-body).

### The subject has a ceiling, held by the helper

`git-guard-prepare` refuses a first line longer than the project's ceiling —
`git-guard.subject-max` in `.claude/vdm-plugins.json`, else **72** characters
(git's own documentation advises 50; a prefix and a scope need the margin).
Characters, not bytes. The refusal names the length and where the detail goes:
`PROJECT_CHANGELOG.md` when the project keeps one, otherwise a body after a blank
line. Nothing is prepared; shorten the subject and run it again. The commit reminder
names the number before the first prep.

A ceiling in words did not hold. Measured 2026-10-08 on the last 40 commits of
every repository on one machine: a median first line of 741 characters in one
project, 100–280 in nine more, 90 in a repository whose own rules said "≤ 80";
the shortest nine of 27 stayed at 39–63. The
mechanism is the format detection below: with no rule of its own, a project's
`git log` is the sample, so every long subject licenses the next. A project that
wants a different ceiling sets the number; there is no flag to pass one long
subject, because the escape would become the habit.

### A crystal's «С чего браться» left behind

A crystal may open with where to start on it, and the session start of `vdm` prints its first step.
When a commit brings a new Decision Log entry, or closes or drops the item of a step the block names,
and the block is as it was in `HEAD`, `git-guard-prepare` says so:

    git-guard-prepare: ⚠ «С чего браться» was not touched, and this commit changes what it rests on:
                         docs/tasks/queue/workitem.md
                           the next session is told to begin with:  ▶ Measure the queue
                           new in the Decision Log: #2 / 2026-01-11 / Parse first

It never refuses. Read the block against the commit: the order changed — rewrite its steps; it stands
— set today's date in it, which is how "read, and still right" is written. The date alone is no answer
to a step that is done or dropped. Then `git add` the crystal and prepare again with `--supersede`;
where the assistant commits itself the commit is already made, and the block goes in the next one, at
once. Silent for a crystal without the block, a closed one, a new item or sidetrack, and an item
closed that is no step of the block. Off with the suite: `crystal.enabled: false`. The comparison is
`${CLAUDE_PLUGIN_ROOT}/lib/crystal-entry-check.sh`, over what enters the commit and `HEAD`.

### Documents this commit may leave behind

Before the line, `git-guard-prepare` names the documents outside the commit that name an identifier
its code **removed or rewrote**, or that its code points at with `@see`:

    git-guard-prepare: documents this commit may leave behind — they name what its code removed or
                       rewrote, and are not in it:
                         docs/setup.md — `old_option`

It never refuses over it: a pair is a reason to read a document, not proof that it is wrong. Read
each; one that is now wrong is fixed, `git add`-ed and prepared again with `--supersede`, so the fix
goes into the same commit. When all are still right, the line stands as printed. The full list —
past `+N more` — is `git-guard-prepare --check`, which writes nothing and keeps the waiting line. Off together with
the vdm reminder: `docs-sync.enabled: false` in `.claude/vdm-plugins.json`. The pairs come from
`"${CLAUDE_PLUGIN_ROOT}/lib/docs-pairs.py"`, the same function as the vdm docs-sync reminder's. The
search has a deadline (10 s, `GIT_GUARD_DOCS_PAIRS_TIMEOUT`); past it the line is still prepared, and
`documents not checked — the search … ran past 10 s` says that no pairs were looked for, not that
there are none.

### Recovery: if the assistant ran `git commit` directly

The PreToolUse hook intercepts `git commit` and `git push` and emits PROJECT COMMIT FORMAT, STAGED CHANGES, and recovery instructions. Treat that output as a soft reminder to switch to the prep workflow above — do not retry `git commit` from Bash. Instead, prepare a message file via `git-guard-prepare` (using the format rules the hook just emitted) and hand off `git commit -F <path> -- <paths>`.

### Format detection priority (used by the hook)

When the hook intercepts `git commit`, it detects the project's commit convention in this order (all built into `git-guard-hook.py`):

1. `git config commit.template` (Git's native template system)
2. `.gitmessage`, `.gitmessage.txt`, or `.git-commit-template` in the repo root
3. `commitlint.config.*` / `.commitlintrc*` → signals Conventional Commits
4. Commit section in `CLAUDE.md`, `CONTRIBUTING.md`, `docs/CONTRIBUTING.md`, or `README.md`
5. Pattern detection from `git log -30` (recognizes `[+]/[-]/[*]`, `feat:/fix:`, gitmoji)
6. Generic fallback (brief imperative ≤ 50 chars)

Whatever the source says about style, the length is capped by the helper (see
[The subject has a ceiling](#the-subject-has-a-ceiling-held-by-the-helper)).

The fallback table below applies only when nothing else can be detected (fresh repo, no log, no docs, no config — rare).

### Default fallback table (when nothing else detected)

| Prefix | Meaning |
|--------|---------|
| `[+]` | New feature |
| `[-]` | Bugfix |
| `[*]` | Other change |

Examples:

```
[+] Add git-guard skill with pre-tool-use hook
[-] Fix token expiry in auth middleware
[*] Update dependencies to latest versions
```

Brief imperative, ≤ 50 characters total.

## Manual Invocation

`/vdm-git:guard` — run pre-commit review:

### Phase 1: Status

Run in parallel:
1. `git status`
2. `git diff --cached --stat`
3. `git log --oneline -5`
4. `git branch --show-current`

Report:
```
Git Guard Review:
   Branch: {branch}
   Staged: {N files}
   Last commit: {hash} {message}
```

### Phase 2: Safety Checks

```
Safety Checks:
   [ ] No sensitive files staged (.env, credentials, keys)
   [ ] Staged changes are intentional
```

### Phase 3: User Decision

Prepare the message via `git-guard-prepare '<subject>'` and present the `git commit -F <path> -- <paths>` line as inline code (see [Auto-prep workflow](#auto-prep-workflow)). Surface anything unexpected in the diff so the user can decide whether to run it, adjust the wording, or abort.

## Crystal pre-commit backup

Companion to the `crystal-*` suite in the sibling `vdm` plugin. The
primary `crystal-completion-guard` is a PreToolUse hook — it catches the
assistant flipping a workitem to `status: done` with unchecked items
remaining. The backup catches the same drift from the **other** side: a
user editing the workitem directly in their IDE and committing it,
bypassing the assistant entirely.

Script: `${CLAUDE_PLUGIN_ROOT}/scripts/crystal-precommit-check.sh`. Reads
the staged paths and checks each staged workitem (folder-style
`<root>/<slug>/workitem.md` or flat `<root>/<slug>.md`) under **every** crystal
root the suite resolves: the ones in `.claude/vdm-plugins.json`
(`crystal.paths`, or `crystal.path`), otherwise each `tasks/` directory found in
the repository — typically just `docs/tasks/`. Exits 1 with a diagnostic per
offending file when `status: done` ships with unchecked items.

### Activating in a downstream project

Add to your repo's `.githooks/pre-commit` (and activate the hooksPath once
with `git config core.hooksPath .githooks`). It takes two blocks: the
resolver, pasted **once per hook file** and shared with the
[U+FFFD guard](#ufffd-corruption-that-arrives-by-batch-write) below, and then
the gate itself.

```bash
# vdm-git gate resolver — shared by the vdm-git gates; paste it once per hook.
# Prints where vdm-git's <script> is: inside the marketplace checkout the
# harness has REGISTERED (known_marketplaces.json → installLocation). That
# checkout is unversioned, so the path survives plugin updates, and asking the
# registry means an abandoned second clone of the same marketplace is never
# picked — a glob over marketplaces/* returns clones by name, not by which one
# is live. With no registry to ask it falls back to that glob, and refuses to
# guess between two copies. On failure it prints nothing and says why on
# stderr; it never fails the hook by itself, so it is safe under `set -e`.
vdm_git_gate() {
  vdm_rel="vdm-git/scripts/$1"; vdm_found=""
  vdm_locs=$(for vdm_reg in "$HOME/.claude/plugins/known_marketplaces.json" \
                            "$HOME/.qwen/plugins/known_marketplaces.json"; do
      if [ -f "$vdm_reg" ]; then
        { grep -o '"installLocation"[[:space:]]*:[[:space:]]*"[^"]*"' "$vdm_reg" || true; } |
          sed 's/.*"\([^"]*\)"$/\1/'
      fi
    done) || true
  if [ -n "$vdm_locs" ]; then
    vdm_found=$(printf '%s\n' "$vdm_locs" | while IFS= read -r vdm_loc; do
        if [ -x "$vdm_loc/plugins/$vdm_rel" ]; then printf '%s\n' "$vdm_loc/plugins/$vdm_rel"; fi
      done) || true
  else
    vdm_found=$(for vdm_c in "$HOME"/.claude/plugins/marketplaces/*/plugins/"$vdm_rel" \
                             "$HOME"/.qwen/plugins/marketplaces/*/plugins/"$vdm_rel"; do
        if [ -x "$vdm_c" ]; then printf '%s\n' "$vdm_c"; fi
      done) || true
  fi
  if [ -z "$vdm_found" ]; then
    # Say so. A gate that cannot find itself must not look like a gate that
    # found nothing to report.
    echo "[vdm-git] $1 not found — is vdm-git installed?" >&2
  elif [ "$(printf '%s\n' "$vdm_found" | grep -c .)" -gt 1 ]; then
    echo "[vdm-git] several copies of $1 — not guessing which one is live:" >&2
    printf '%s\n' "$vdm_found" | sed 's/^/  /' >&2
  else
    printf '%s\n' "$vdm_found"
  fi
}
```

```bash
# Crystal completion-discipline backup gate (from vdm-git plugin).
# Needs the resolver above. CRYSTAL_PRECOMMIT_CHECK overrides it (CI, a
# non-standard install, a fork).
crystal_check="${CRYSTAL_PRECOMMIT_CHECK:-$(vdm_git_gate crystal-precommit-check.sh)}"
if [ -n "$crystal_check" ]; then
  "$crystal_check" || exit 1
fi
```

**Why the resolution, not a pinned variable.** The earlier form was
`[ -n "${CRYSTAL_PRECOMMIT_CHECK:-}" ] && …` — with the variable unset the
whole conjunction is false, the commit proceeds, and nothing is printed. The
gate then fails *indistinguishably from passing*, which is the exact defect
this suite keeps finding elsewhere. Measured 2026-09-03 (by the `vdx` agent,
across one machine and 12 repositories): the variable was set in no shell
profile and no settings file, so the distributed snippet was assembled in zero
repositories — while a count based on "the hook file exists" reported one.
Two consequences, both applied above: resolve the path instead of demanding it
be pinned by hand (install drops from three steps to two), and **be loud when
resolution fails** — an unresolvable gate is a broken gate, not a quiet one.

**Why the registry, not the first clone a glob finds.** Up to vdm-git 2.15.1 the
snippet took the first match of
`~/.claude/plugins/marketplaces/*/plugins/vdm-git/scripts/…`. Observed
2026-09-25 on the machine this suite is developed on: two clones of the same
marketplace side by side — the live one, and an abandoned one six months stale
(vdm 2.1.0) that the harness no longer referenced. A glob returns matches by
name, and the live clone happened to sort first. With the names the other way
round, every commit would have been checked by the stale copy, and nothing
would have said so. The harness's own registry names the live checkout, so the
resolver asks it first. The glob is only the fallback when there is no registry
to ask, and there it refuses to guess between two copies — it names both, so
the stale one can be removed.

The unversioned marketplace path is stable across plugin updates, unlike
`…/plugins/cache/<marketplace>/vdm-git/<version>/…`, whose version segment
moves on every release. Both harness roots (`.claude/`, `.qwen/`) and any
marketplace name are covered. The gate script itself still fails open on
internal errors, so this hook entry is safe in a repo that has no crystal
workitems yet. Both blocks are run exactly as written here by the upstream red
tests: `cc-vdm-plugins → tests/githook-snippets.test.sh`.

### Why three layers (DL #7)

| Layer       | Where it fires                 | What it catches                          |
|-------------|--------------------------------|------------------------------------------|
| PreToolUse  | Assistant Write/Edit/MultiEdit | Assistant typo / context-pressure drift  |
| Stop hook   | End of assistant turn          | Reminder to address open items           |
| pre-commit  | User's `git commit`            | Direct IDE edits bypassing the assistant |

No layer is sufficient alone. The pre-commit gate is the "last line of
defense" — by the time it fires, the assistant didn't catch the drift,
which is exactly when you want a deterministic check.

## U+FFFD: corruption that arrives by batch write

U+FFFD, the replacement character, is what a truncated multi-byte codepoint
decodes to. A batch write across many files is how it arrives: one interrupted
Cyrillic letter becomes two of these, everything around it looks intact, and
nothing reports it. Origin incident: 21 corruption points across 11 files,
found three weeks later.

It is checked on **two surfaces**, and the split matters more than the check:

| Surface | Covers | Installation |
|---------|--------|--------------|
| `git-guard-prepare` | every commit the assistant prepares — i.e. the side that produces the corruption | none |
| `${CLAUDE_PLUGIN_ROOT}/scripts/fffd-precommit-check.sh` | commits made by hand or from an IDE, which the helper never sees | once per clone |

The helper refuses before it writes the message file and names the offending
lines; nothing is emitted, so there is no stale command to run by mistake.

The pre-commit script reads the **staged blob** (`git show :path`), never the
working tree — an unstaged fix does not travel with the commit, and an unstaged
breakage is not part of it either. It also refuses when it cannot read the
index at all: an empty file list from a failed command is the exact shape of a
check that silently did not run.

What both surfaces do **not** read:

- **A file git treats as binary** — `-` in `git diff --numstat`, the same verdict
  that makes `git diff` print "Binary files differ". In a PDF or an image the
  bytes `EF BF BD` are data, and a gate that blocks a legitimate attachment
  trains everyone to go around it. A file that git reads as text but the project
  knows is not: mark it `binary` in `.gitattributes`, and git and this check
  agree by construction.

And what they do read, including the two cases they once missed:

- **A renamed file** — renames are split into delete + add, so a file moved and
  damaged in the same commit is read under its new name.
- **From any directory** — the helper reads the index's paths from the top of the
  work tree; run from a subdirectory it used to find no file and pass in silence.

### Activating in a downstream project

Paste the resolver from the [crystal backup above](#activating-in-a-downstream-project)
once per hook file — if the crystal gate is already in the hook, the resolver is
too — and then:

```bash
# U+FFFD guard (from vdm-git plugin). Needs the resolver above.
# FFFD_PRECOMMIT_CHECK overrides it.
fffd_check="${FFFD_PRECOMMIT_CHECK:-$(vdm_git_gate fffd-precommit-check.sh)}"
if [ -n "$fffd_check" ]; then
  "$fffd_check" || exit 1
fi
```

Whether that chain actually resolves is a property of the machine and the
clone, not of the repository — so it is not something this plugin can report
on. A gate is wired when the chain resolves, never when its file exists.

## Configuration

Helper: `git-guard-prepare`, `${CLAUDE_PLUGIN_ROOT}/bin/git-guard-prepare` — on the PATH where the harness put the plugin's `bin/` there.
Block hook: `${CLAUDE_PLUGIN_ROOT}/scripts/git-guard-hook.sh` — a thin wrapper that
keeps the guard fail-closed (a missing or crashing `python3` blocks a commit-shaped
command instead of letting it through silently); the guard itself, including
`BLOCKED_PATTERNS`, is `${CLAUDE_PLUGIN_ROOT}/scripts/git-guard-hook.py`.
Handoff check at the end of a turn: `${CLAUDE_PLUGIN_ROOT}/scripts/git-guard-stop-check.sh` — passes the answer to `git-guard-prepare --check-handoff`, which knows the waiting line.
Reminder: `${CLAUDE_PLUGIN_ROOT}/scripts/git-guard-reminder.sh` — gated by `enabled` / `mode` in `.claude/vdm-plugins.json`.
Own stage: `${CLAUDE_PLUGIN_ROOT}/scripts/git-guard-own-stage.sh` — around each Bash call, writes what this session staged into its waiting line's record; blocks nothing.
Subject ceiling: `git-guard.subject-max` in `.claude/vdm-plugins.json` (default 72) — see [The subject has a ceiling](#the-subject-has-a-ceiling-held-by-the-helper).
The assistant's grant: `git-guard.assistant` in the committed `.claude/vdm-plugins.json`, printed by `git-guard-prepare --grant` — see [A project that grants commit or push](#a-project-that-grants-commit-or-push).
Crystal backup: `${CLAUDE_PLUGIN_ROOT}/scripts/crystal-precommit-check.sh` — see [Crystal pre-commit backup](#crystal-pre-commit-backup) above.
U+FFFD guard: `${CLAUDE_PLUGIN_ROOT}/scripts/fffd-precommit-check.sh` — see [U+FFFD](#ufffd-corruption-that-arrives-by-batch-write) above; the same check runs inside `git-guard-prepare`, where it needs no installation.
