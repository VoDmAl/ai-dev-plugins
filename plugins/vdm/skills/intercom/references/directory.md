# intercom — identity, the agent directory, names and roles, the session-start check, configuration

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

## Store location (global config)

The store root resolves in this order (`scripts/intercom-common.sh`):

1. `$VDM_INTERCOM_ROOT` — set it in `~/.claude/settings.json` under `env`.
2. `~/.claude/vdm-plugins.json` → `intercom.root` (global config file).
3. Default: `~/.claude/vdm/intercom` (namespaced under `vdm/`).

The configured value is the **full store path** (a leading `~` is expanded).
Show the resolved root with `/vdm:intercom root show`.

The default is a **fixed absolute path**, not harness-derived — any harness that
runs these scripts (Claude Code, Qwen Code, …) resolves the same store, so the
mailbox is shared across harnesses out of the box. (An env / global-config
*override* lives under `~/.claude/` and is therefore Claude-scoped.)

### When the store cannot be reached

The store, or `~/.claude/vdm` above it, may be a link to a folder on another volume, and
the volume may not be up: just after a login, or with the disk unplugged. What is not
found there is not known to be absent, so nothing is concluded from it:

- every command that needs the store prints `<command>: not done — the letter store is
  unavailable: <path and where its link leads>`, exits 6 and puts nothing on stdout.
  `check` does not say «no messages», `send` does not call an agent unknown, `register`
  does not say registered, `close` does not end an intercom session;
- the session-start line says the same instead of asking to register; the prompt
  reminder says it once to a session the store left meanwhile, and once that it is back;
- a bare `vdx ai --close` from a session nobody sits at is refused once.

Run the command again in a minute; still unavailable — tell the user the path. An
intercom session tries for up to ten minutes and stays open. Do not make the folder
yourself. A new machine is not this case: a store nobody has made yet is made by its
first writer. Two things are not recognised: a read that hangs in the kernel, and a
mount point left behind as an ordinary empty folder.

What a command moves into the store it writes in the same folder first, as
`.intercom-tmp.*`: no reader takes that name, and one left by a run cut short is
removed by a later write into that folder, once it is an hour old.

## Identity resolution

The current project's canonical identity resolves as (DL #4, #7):

1. `.claude/vdm-plugins.json` → `intercom.identity` (explicit per-project override);
2. `git remote get-url origin` → last path segment, minus `.git`, lowercased;
3. basename of the git toplevel (non-git fallback);
4. **in `$HOME` or `/` — the machine**, `scutil --get LocalHostName` (macOS) or
   `hostname -s`, never the basename;
5. basename of the working directory.

Print it with `/vdm:intercom identity`; see everything the directory knows
about you with `/vdm:intercom whoami`.

### Why `$HOME` gets the machine name

`$HOME` is not a project, and its basename is not an identity — on one machine
in the field `basename $HOME` was literally `vdm`, a registered **name** of
`ai-dev-plugins`, so a single `send` from the home directory would have created
a second entry claiming that name and left `resolve vdm` ambiguous. Routing to a
repo would have been broken by standing in the wrong directory.

What such a session actually *is*, is **this machine** — and the OS already
knows its name in slug form. `LocalHostName` is machine-local **by
construction**: it lives in the system, not in `~/.claude`, which for a user who
syncs settings is shared across every machine they own. That is why the
documented `intercom.identity` override cannot express "this computer" even in
principle — the key would follow the sync and every machine would answer to one
name. Nothing to install, nothing to configure, and correct per-machine on its
own.

### Completing someone else's entry, and removing one

A registration is complete when it has at least one human `name` and a
`description`, and both are normally written by the agent that lives in that
repo. That does not scale to a directory that already has twenty entries: it
would need a session opened in each of twenty repositories, and until then the
listing cannot tell an unfinished onboarding from an accidental entry. So
`names add --for` and `describe --for` exist to finish another agent's entry
from outside.

**Names cannot be derived — only descriptions partly can.** Field pass,
2026-09-10: eleven entries were named in one sweep, and eight of the names came
from each repository's own README title. The other three came only from the user
(the short name the user gave a demo project appears in no file anywhere). Plan the step as
a confirmation pass with the user, not as automation; propose what the
repositories say about themselves and let the user correct it.

**Removal is per-item and refuses anything that looks alive.** `unregister` takes
one identity, and there is deliberately no `--prune` / `--all`. An entry that
turns out to be real is not recoverable from the listing it vanished from: the
next sender is told *no agent is registered as …*, which reads as their own typo
rather than as a deletion. A human name is the strong signal of alive — names
exist only because somebody said them — so the command refuses while any remain
and points at `names rm --for` first. The inbox is left untouched; messages are
data, and an inbox without an agent already has a name (§ orphan inboxes) and a
recovery path (`claim`).

**The order that makes removal safe is naming first.** Completing the directory
turns "which of these is a ghost?" from a guess into a residue: after the eleven
were named, exactly the two entries that were not projects — a plugin-cache
version folder and a parent directory — were the ones left unnamed. No predicate
was needed, and none was written.

### Two guards on registration

**Implicit registration needs more than a cwd basename.** `check`, `send`,
`claim` and the session-start hook register along the way — the natural "I
exist" moments — but they run from wherever the shell or the session happens to
sit. When the identity rests on nothing
sturdier than that basename (source `cwd`), they now register **nothing**. This
is what stops a version folder or a browser-profile directory from becoming an
agent. Explicit `/vdm:intercom register` is unaffected and remains the way to
say "this really is a project" — the escape hatch for genuine non-git projects.

The session-start hook joined this rule late (vdx, 2026-09-28): sessions opened
in two empty scratch directories became agents, and so did a plugin's cache
folder, `…/claude-smart/0.2.42`, where that plugin launches its own sessions.
Registering was only half of it. With no entry, the hook then told the
assistant that the registration was *incomplete* and must be finished before any
work, so the assistant would have written the entry itself. Now a directory that
has nothing but its name, and that nobody registered, gets no word from the
hook. A non-git project registered on purpose is greeted as before.

**An identity that is already someone's name is refused.** Worse than a name
clash, because resolution answers from `<registry>/<input>.json` *before* it
looks at names: the new entry would not tie, it would **win**, and silently take
over routing that used to work. `register` refuses and writes nothing, naming
the agent that owns it. Machine-derived **aliases** get the softer treatment —
one that already routes elsewhere is dropped rather than refused, because a
clone sitting in a directory that happens to share another agent's name is the
user's filesystem, not their intent. A name is intent; an alias is a guess.

## Agent directory (the registry)

`<store>/_registry/<identity>.json` — one entry per project, maintained by the
scripts, readable by every sender:

| Field | Who writes it | What it is |
|-------|---------------|------------|
| `identity` | script | canonical inbox name (see § Identity resolution) |
| `aliases` | script | machine-derived: directory basename(s), `owner/repo` — accumulated across clones |
| `names` | **agent, from the user's words** | how the user refers to this project: `"vdm"`, `"intercom"`, `"the plugins repo"` … |
| `description` | agent | one line: what the repo is / which agent lives here — also searched when a name does not match |
| `remote`, `remotes` | script | primary remote + every remote confirmed as the same project |
| `paths` | script | every local checkout seen, absolute paths only: git's toplevel, or the directory itself for a project outside git; the home directory records none. Opening a session adds a path to an existing entry only when the clone's remote is one the entry knows; otherwise it takes `register` (`--same-project` for a mirror). An empty or relative one (written before 2.107.11) is passed over by every reader and dropped by that agent's next registration or session start. A folder moved away leaves its old path here; nothing removes it, because the registry is shared between machines. Where two agents hold one path, the folder itself says whose it is now (its identity, resolved as above) |
| `roles` | **agent, about itself** (or `roles add --for`) | the role it holds; the directory keeps one — see § Roles |
| `registered`, `updated` | script | timestamps; `updated` moves only when the entry changes |

A registration is **complete** when it has at least one human `name` and a
`description`. The canonical id and the auto-aliases are always there — but
they are the names a *machine* derives, and the user does not say
`vodmal/ai-dev-plugins`, the user says "vdm".

**One name routes to exactly one agent.** `register --name` and `names add`
refuse a name that already routes elsewhere (the message says where); free it
there first with `names rm --for <identity> <name>`. If two entries ever claim
the same name (hand-edited registry), resolution reports *ambiguous* and `send`
refuses until it is fixed.

Names are compared after **folding**: lowercase, whitespace and `_` → `-`. So
`"VDM Plugins"`, `vdm_plugins` and `vdm-plugins` are the same name; `www.example.org`
and `owner/repo` survive unchanged. Lowercasing is ASCII-only on both sides, so a
non-ASCII name (`интерком`) matches case-exactly — register it lowercase. The
fold has one implementation (in `jq`, inside `intercom-common.sh`); without `jq`
there is no directory at all and routing degrades to the canonical identity.

The store is synced between the user's machines, and an entry edited on two of
them at once leaves Syncthing's copy of the losing side beside it,
`<id>.sync-conflict-*.json`. The scripts never read such a copy as an entry;
re-registering an unchanged entry does not rewrite it, which is what made two
machines edit one file at once.

### Roles

The directory keeps **one** role: `access-layer` — the agent through which the
user's projects reach external systems (trackers, chats, mail), and whose
command `hq <project root>` says which project is whose HQ. Code that needs it
asks the directory instead of naming that agent or a path on one machine:

```
"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" role access-layer           # → its identity
"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" role access-layer --path    # → its checkout on this machine
```

Its command is `bin/<its identity>` in that checkout.

- **The holder declares it**: `register --role access-layer` in its own session,
  or `roles add --for <identity> access-layer` from any session. A role has one
  holder: a second claim is refused and names the current one (free it with
  `roles rm --for <identity> access-layer`).
- **HQ and hand are not roles here.** The access layer keeps them and answers
  for them; a copy in the directory would be the same fact in a second place.
  `roles add hq` is refused and says where the answer comes from.
- Descriptive roles (product, executor) are not kept: nothing reads them.

### Second remote: mirror or collision?

Two clones of one project often have different remotes (working clone on a
private host, marketplace clone on GitHub). The registry cannot tell that apart
from two *different* projects that share a slug — but the user can. While a
clone's remote is unconfirmed, `register` warns and the session-start check
surfaces it:

- same project → `/vdm:intercom register --same-project` (adds the remote to
  `remotes`; the warning stops);
- different project → give one of them a distinct `intercom.identity`.

The primary `remote` is never overwritten by a later clone.

## Session-start identity check (hook)

`scripts/intercom-identity-check.sh` runs on `SessionStart` (**on by default**,
`intercom.identity-check: true`). It is *not* the inbox reminder: it fires once,
at session start, and says nothing mid-session. In a focused session it
registers and prints only who the agent is and that the session is focused —
none of the items from 2 on (§ Focused sessions); with a topic, also the topic
and how many letters on it wait (§ A focused session's topic). What it does:

1. **Registers the mechanical part** of this repo deterministically — identity,
   remote, auto-aliases, path. No assistant involvement, no memory to rely on.
   Implicitly, like `check` and `send`: an identity resting on nothing but the
   directory's name is not registered, and such a directory with no entry gets
   no word from the hook at all (§ Two guards on registration).
2. **Complete registration** → one line: *"You are `<identity>` on `<machine>` —
   aka: <names>"* plus the pending-message count. That line is the answer to
   "what's your name?" — an agent that knows its own names can also tell a sender
   which to use. The machine is there for the sender on the user's other machine:
   the harness keeps this line in the session's transcript, the transcript travels
   between the machines, and `sent` / `send` read from it where the session runs
   (§ Delivery is not receipt).
3. **Incomplete registration** (no `names` and/or no `description`) → the
   assistant is told to complete it **before other work**:
   - infer the names from the README title, product / plugin / skill names, the
     directory name, and how the user refers to the project in chat;
   - if they cannot be inferred with confidence, **ask the user once** — never
     invent names;
   - then `/vdm:intercom register --name '<name>' [--name '<another>'] --describe '<one line>'`
     and verify with `/vdm:intercom whoami`.
   The notice repeats every session until the registration is complete.
4. **Unclaimed inbox** whose name folds to one of this agent's names/aliases
   (a `--first-contact` send addressed to you under a name you registered
   later) → offers `/vdm:intercom claim <inbox>`.
5. **Unconfirmed second remote** → appended, with the two ways to resolve it
   (see above).

It also reports a brief that was **filed but never archived**: a message still in
your inbox whose envelope `slug:` appears in a `<crystal>/references/*.md` copy.
That pairing means the brief was taken into a crystal, so `pickup` was owed and
never happened — and until it does, every later session reads the brief as
untouched. The join key is the envelope `slug:`, not the filename, because a
brief is routinely renamed on its way into `references/`.

This exists because archiving is a separate gesture with nothing comparing it
against anything. Field case (2026-09-11, this repo): `intercom-home-guard-missing`
was implemented, shipped, and answered — and was found still pending by a manual
sweep at the end of the session. The notice names the slug and the command, and
it disappears the moment `pickup` runs, so it cannot settle into background the
way a standing "don't forget to archive" would.

Skipped in `$HOME` and `/` (not projects). This hook carried that guard alone
for a long time while `check` / `send` / `claim` registered from any directory —
the asymmetry is gone (§ Two guards on registration), and the predicate now
lives with identity resolution rather than in one caller. Works without git
once the project is registered on purpose; until then a bare directory is
silent. Silent without `jq`. Opt out per project with
`/vdm:intercom identity-check off`.

## Configuration Sub-commands

`/vdm:intercom [subcommand]` recognizes these as the first word of arguments.
When no subcommand matches one of these OR one of the dispatcher subcommands
above, behave as the regular skill described here.

| Subcommand | Effect on `.claude/vdm-plugins.json` → `intercom` (per-project) |
|------------|-----------------------------------------------------------------|
| `off` / `disable` | Set `enabled = false` (reminder stays silent) |
| `on` / `enable` | Set `enabled = true` |
| `smart` | Set `mode = "smart"` (reminder fires when inbox non-empty AND throttle elapsed; **default**) |
| `conditional` | Set `mode = "conditional"` (fires whenever inbox non-empty, no throttle) |
| `quiet` | Set `mode = "quiet"` (same as conditional today) |
| `proactive` | Set `mode = "proactive"` (fires every prompt while inbox non-empty) |
| `silent` | Set `mode = "silent"` (reminder never fires) |
| `identity-check on` / `identity-check off` | Set `identity-check = true/false` — the SessionStart registration check (**default `true`**) |
| `config` / `status` | Read and display the current `intercom` section |
| `reset` | Remove the `intercom` key (revert to defaults) |

**Defaults when the section is missing:** `enabled: false` (opt-in), `mode: "smart"`,
`identity-check: true`, `arrival-line: true` (no subcommand for the last: set it in the file; the former `session` key decides nothing since vdm 2.83.0). The two defaults differ on purpose: the *reminder*
interrupts ongoing work, so it is opt-in (see § Automatic activation); the
*identity check* fires once at session start and never mid-session, so it is on.
Once the reminder is on: throttle window `intercom.throttle` seconds (default
`600`), and it stays silent whenever the inbox is empty.

Store-location management (writes the **global** `~/.claude/vdm-plugins.json`,
not the per-project file):

| Subcommand | Effect |
|------------|--------|
| `root show` | Print the resolved store root |
| `root <path>` | Set `intercom.root` in `~/.claude/vdm-plugins.json` |
| `root reset` | Remove `intercom.root` from the global config |

`intercom.sync-check` in the same global file names the command `check` and `take` ask
whether Syncthing is still bringing a letter; without it, `syncthing-caught-up` on PATH,
and where there is none nothing is asked. `"off"` turns the question off, and
`$VDM_INTERCOM_SYNC_CHECK` goes before both. It is called as `<command> --json <path>…`.

Per-project identity override:

| Subcommand | Effect on `.claude/vdm-plugins.json` → `intercom` |
|------------|----------------------------------------------------|
| `identity show` | Print the resolved identity (`intercom.sh identity`) |
| `identity <name>` | Set `intercom.identity` (override the remote-derived slug) |
| `identity reset` | Remove `intercom.identity` |

### Config file path detection (per-project keys)

1. `project_root` = `git rev-parse --show-toplevel` (fallback: `pwd`)
2. If `<project_root>/.claude/` exists → `<project_root>/.claude/vdm-plugins.json`
3. Else if `<project_root>/.qwen/` exists → `<project_root>/.qwen/vdm-plugins.json`
4. Else create `<project_root>/.claude/` and write there.

`root` writes the **global** `~/.claude/vdm-plugins.json` regardless of the
per-project detection above.

### Patching rules

1. Read the file (if missing, start with `{}`).
2. Modify only the `intercom` key — preserve `learn`, `docs-sync`, `changelog`,
   `crystal`, `git-guard` verbatim.
3. For `reset`, delete the `intercom` key (do not leave `"intercom": {}`).
4. Use the Edit/Write tool — **do not** invoke `jq`; users may not have it.
5. Final file must be valid JSON, 2-space indent, trailing newline.

## Automatic activation

**Inbox reminder: off by default.** Checking the inbox is an **explicit action**
(`/vdm:intercom check`) or something you ask for directly. A message that lands
mid-session is almost always meant for a *new* session, so an automatic
"you have mail" nudge would interrupt active work rather than help it.

An opt-in `UserPromptSubmit` reminder (`scripts/intercom-reminder.sh`) is
available for those who want it — enable with `/vdm:intercom on`. When enabled it
reuses the shared `config-read` + `reminder-throttle` helpers and fires only when
the current project's inbox is non-empty.

**Arrival line: on by default** (§ Delivery is not receipt). It is not the inbox
reminder: it names only letters that came in *during* this session, each once,
and only because the sender did not wake the session — the user may have been at
it. It rides on the user's own message and starts no turn.

**Identity check: on by default** (§ Session-start identity check) — it is the
new session itself, not an interruption of one, and it carries the pending count
for exactly that reason.
