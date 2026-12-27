# ai-dev-plugins — Dmitry Vorobyev

AI-powered plugins and extensions for development tools.

## Naming Convention & Scope

**`ai-dev-plugins`** — the umbrella repository for plugins across AI-assisted development tools (Claude Code, Qwen Code, and others).

`dev` was chosen over `code` intentionally: it covers the full development lifecycle — coding, QA, tech writing, DevOps, and beyond.

**Specialization path** (when this repo grows too broad):

| Repository | Scope |
|------------|-------|
| `ai-dev-plugins` | Cross-tool, general-purpose (this repo) |
| `ai-code-plugins` | Code-specific: linters, refactoring, code generation |
| `ai-qa-plugins` | QA: test generation, coverage, bug detection |
| `ai-docs-plugins` | Documentation: tech writing, API docs, changelogs |
| `ai-ops-plugins` | DevOps: CI/CD, deployment, monitoring |

Until specialization is needed, everything lives here.

## Available Plugins

### `vdm` — Core SDLC Workflow

| Skill | Command | Description |
|-------|---------|-------------|
| docs-sync | `/vdm:docs-sync` | Smart documentation discovery & sync (adapts to any project structure) |
| docs-distill | `/vdm:docs-distill` | The **synthesis layer** — the summary view that must be *rebuilt*, not appended to |
| learn | `/vdm:learn` | Intelligent knowledge integration with scenario detection |
| retro | `/vdm:retro` | Do the shared rules work? Reads the owner's turns across every session on the machine: which rules still fail where they were delivered, which failures repeat in two or more projects with no rule |
| changelog | `/vdm:changelog` | Project change tracking in `PROJECT_CHANGELOG.md` |
| crystal-grow | `/vdm:crystal-grow` | Start (or promote) a workitem under `docs/tasks/<slug>/workitem.md` |
| crystal-bud | `/vdm:crystal-bud` | Capture a sidetrack into the active (or routed dormant) workitem |
| crystal-cut | `/vdm:crystal-cut` | Close a workitem — sweeps unchecked items, blocks done-transition if any remain |
| crystal-cave | `/vdm:crystal-cave` | View all crystals + sidetracks + decision-log summaries (read-only) |
| crystal-migrate | `/vdm:crystal-migrate` | Batch-migrate a repo's legacy task docs into the crystal folder-stem layout |
| intercom | `/vdm:intercom` | Central cross-agent/cross-session message store (send / check / pickup / reply) outside all repos, with an agent directory (identity + the names the user says) kept complete by a SessionStart check |
| wrap | `/vdm:wrap` | Before a clean session: find what exists only in the chat, write it where the next session reads it, one commit, a start phrase with a slug; `--clear` — everything into a crystal or a note, no phrase; `--done` — the work of a focused session is over: may it be closed, whose each thing left is, what brings it back |
| brainstorm | `/vdm:brainstorm` | Think a question through before doing anything about it: facts collected by the assistant, the need behind the question, options that differ in kind, the user's decisions as numbered questions with a recommended answer, the result written into a crystal |

### `vdm-git` — Git Safety (optional)

| Skill | Command | Description |
|-------|---------|-------------|
| guard | `/vdm-git:guard` | Blocks commit/push until user confirms, enforces commit message format |

### `vdm-comms` — Meetings & Correspondence (optional)

For a repository that keeps meetings and letters as files: `meetings/<date>-<slug>/`
with agenda/prep/index, a file per series, and `comms/` letters beside each track.

| Skill | Command | Description |
|-------|---------|-------------|
| meetings | `/vdm-comms:meetings` | The contract over a meetings tree — what is checked, how to configure it, how to onboard a repo that already has one. Since v0.37.0 every version of an outgoing letter is kept as it is written — before and after a write or a shell command that names it — with the owner's turn that led to it, outside the repository (`comms-versions.py list\|diff`). Since v0.48.0 the parse of a held meeting: a subagent's prompt template, its report checked before a line reaches a track, the questions left for the owner as checkboxes in the record's «Unclear» section and named at session start; and an agent's letter filed as it came (`comms-new.py --in`). Since v0.50.0 a short reply is one call (`comms-new.py --text`), a letter's file is read once for every tool (`comms-letter.py --json`: recipients, subject, text, attachments), and the `📎` section is where its attachments are read from. Since v0.51.0 a draft is checked for markup its channel does not show |
| index | `/vdm-comms:index` | Rebuild the generated layer: the registry, the per-series lists, and the pointer each track's `comms/` gets for a meeting that touched it |
| communications | `/vdm-comms:letters` | What an outgoing text — letter, message, SMS, ticket comment — carries and what stays out: goal, one subject, channel, register, claims with a source, the sender's commitments, the cutting pass, replying in a thread; since v0.48.0 the check before it is shown, with a trace — what the claim the reader acts on rests on, and a second reader (`rests-on`, `reviewed`, the reader's prompt template); since v0.51.0 a person's dated absence in their profile (`away:`), one form for every HQ |
| pending | `/vdm-comms:pending` | Who owes what, to whom and by when — open items across the files a project declares, by owner; and the live `signals/now.md` built from them (v0.13.0): your move, today and tomorrow, led by others, with block ids and `>>@ai` replies kept across rebuilds. Since v0.36.0 it reads the lines Obsidian Tasks writes (`[-]` cancelled closes an item, `[/]` and other states stay open; `(due:: …)` in round brackets is the due field), the session-start line says whose the counts are — `5 overdue (агент 2 · Olga 1 · …)` — and that hook stops at its own deadline and says `NOT CHECKED` instead of being killed in silence |

Three hooks: a `PostToolUse` contract linter, a `PreToolUse` guard that refuses to
create an outgoing letter already claiming `sent:`, and a `SessionStart` drift
signal for the generated layer. All exit silently in a project without a
meetings directory. Dependency: `python3`, standard library only — the
frontmatter reader is vendored so installing the plugin does not add the first
third-party dependency to a project that has none.

The contract is a **floor** distilled from three repositories that grew the same
model independently: extra frontmatter keys, extra sections and a project's own
file classes are never violations. Only what differed between them is
configurable (`comms.meetings-dir`, `track-roots`, `series`).

## What It Does

### docs-sync
Ensures project documentation always reflects current product state. Adapts to any documentation structure — not limited to `docs/features/`.

**Hook (automatic)**: Speaks only when it has a **pair** — a document outside the uncommitted change that names an identifier the change's code removed or rewrote, or that the changed code points at with `@see`. Silent on a clean tree, on a change of documents alone, and when no document names what changed. A name most documents use (the project's own) links nothing and is left out. `git-guard-prepare` (vdm-git) prints the same pairs for the commit it prepares — the moment a fixed document still joins that commit (vdm 2.46.0, vdm-git 2.19.0). A document that contradicts itself is not a pair; finding it takes reading, which is the skill.

**Skill (manual `/vdm:docs-sync`)**: Deep analysis with relevance scoring, cross-reference chains, and concrete "file X, section Y needs change Z" recommendations.

### docs-distill

**Fragments accumulate on their own. Synthesis does not.**

A decision log fills up by itself; `docs/features/` fills up by itself. But the *summary* view — how is this put together right now, are the approaches even consistent, what breaks if I touch it — is never rebuilt, **because nobody asks**. Ten feature docs, each correctly delivered to its own address, still support no conclusion about how the system coheres. `docs-sync` owns the fragment layer; `docs-distill` owns the layer above it.

**Append is not synthesis.** A synthesis document is rewritten to describe the current whole, or it is not synthesis.

**The project decides what synthesis *is*** — an event map, an architecture doc, a domain model. The suite dictates only the *relation*: that synthesis exists, declares what it covers and which question it answers, and hasn't fallen behind its inputs. Declared in frontmatter:

```yaml
---
type: model                                   # human label, no mechanical role
question: "what a reader opens this file to get answered"
covers:                                       # REQUIRED — discovery key + drift input
  - docs/features/*.md
  - src/analytics/
observed: 2026-07-14                          # absolute date of last verification
---
```

`covers:` is the contract precisely because it is what drift is *computed from* — a document without it cannot be drift-checked, so it cannot participate. The tier lives wherever the project puts it; no path is imposed.

**Hook (automatic)**: fires when a synthesis document is older than an input it declares it covers. Drift is a *state*, not a moment — it persists from the edit that caused it until the rebuild that clears it. **Silent in a project that declared no synthesis**: the suite never nags a project into an artifact it didn't ask for.

**Skill (manual `/vdm:docs-distill`)**: rebuilds drifted synthesis; harvests an active crystal by *pulling* the claims that outlive the task out of `## Текущая модель` + Decision Log and writing back only obligations (`- [ ] <finding> → <address>`) — which the existing crystal completion-guard then enforces, with no new gate. If the project has no tier at all, it proposes one.

**Two handoffs with `docs-sync`.** Forward: a feature doc was written that some synthesis covers ⇒ that synthesis is now stale by construction. Backward — and this is the direction that matters: while rebuilding, you hit a capability nothing documents. You cannot synthesize over emptiness. **Synthesis is what exposes the missing fragments.**

### learn
Systematically captures and preserves project knowledge. Auto-detects scenario type (problem/discovery/standard) and routes through appropriate analysis:
- **Problems** → root-cause analysis in the session (timeline from sources → cause with evidence → verification → fix at the mechanism) → knowledge integration
- **Discoveries** → Technical documentation → `docs/llm/` patterns
- **Standards** → Systematic documentation across CLAUDE.md and `docs/llm/`
- **Lessons about the assistant itself** (true in any project) → `~/.claude/vdm/rules.md`, a machine-wide layer the plugin loads into every session at start — written once, not re-learned per project; a new lesson is folded into the whole layer by a subagent rather than appended, and installed by `rules-write.py`, which refuses over a newer file, and over a lost heading without your word
- **Facts about the owner** (how to reach them, how they read a figure — true in any project) → `~/.claude/vdm/owner.md`, one line per fact, loaded into every session at start by its own hook (`owner-facts.sh`, at most 2 000 bytes) beside the layer, never folded into it; installed by `owner-write.py`, which keeps the version it replaces and refuses over a newer file or when a fact would go unnamed; a memory record of such a fact says `scope: owner` and points there with `shared: owner.md`
- **Old memory records with no `scope`** → a pass: `memory-scope.py unscoped <project>` lists them from both memory directories, each with its description, until none is left; what the pass finds to lift goes up at its end, one batch per home

**Auto-activation**: Claude will proactively invoke this skill when:
- Finding solutions after struggling with issues
- Discovering effective patterns worth preserving
- Making mistakes that should never repeat

### changelog
Maintains `PROJECT_CHANGELOG.md` as a concise record of significant project changes. Focus on **what changed and why**, with links to detailed documentation instead of inline descriptions.

**Key principle**: Keep entries SHORT. Link to details, don't duplicate them.

**Entry format**:
```markdown
### ✨ FEATURE: Feature Name
Brief description (1-2 sentences max).
**Ref**: docs/features/feature-name.md
```

**Entry types**: ✨ FEATURE | 🐛 BUG | 🔧 TOOLING | 🏗️ ARCH | 📝 DOCS | ⚡ PERF | 🔒 SEC

### crystal-* suite
Adds workitem discipline to long-running sessions. A *crystal* is an in-repo workitem at `<root>/<slug>/workitem.md` (canonical folder-stem layout) carrying frontmatter (4-tier `status:` taxonomy — Pre-work / Active / Paused / Terminal), main content, a `## Sidetracks` section for побеги, and an optional `## Decision Log` for brainstorm/PRD sessions. The completion gate is the core invariant: the workitem cannot transition to `status: done` while any `- [ ]` checkbox remains anywhere in the file.

**Multi-root (v2.5.0).** Roots auto-discover from the project tree — any `tasks/` directory under project root counts, skipping hidden segments (`.git/`, `.stversions/`, etc.) and `node_modules/`/`vendor/`. Classic single-root repos see `docs/tasks/` discovered automatically; monorepo/vault layouts get `packages/*/tasks/` or `projects/*/tasks/` for free. Override via `crystal.paths` (array of globs) or pin via `crystal.path` (legacy single root). Singleton invariant derives from the number of resolved roots: 1 root → repo-wide singleton (DL #11), ≥2 roots → per-root singleton.

**Three-layer gate** (defense in depth):
- **Primary** — `PreToolUse` hook `crystal-completion-guard` intercepts Write/Edit/MultiEdit on workitems and blocks done-transitions with the five resolution paths (resolve / migrate / cancel / defer / promote-to-stem). Also enforces `superseded-by:` frontmatter for `status: superseded` transitions.
- **Visibility** — `Stop` hook `crystal-stop-reminder` shows the user, at end-of-turn, the active workitems with open items. Its `systemMessage` reaches the user only, so it addresses the user (v2.62.0).
- **Before the first decision (v2.55.0)** — `Stop` hook `crystal-grow-nudge`: an answer with ≥2 questions to the user, or ≥5 numbered steps and a question (v2.62.0: steps alone were reports), from a session that has written into no workitem — with a tool or through Bash — gets one question per conversation — a new crystal or an active one? It goes to the assistant (`additionalContext`), not to the user, so the assistant proposes the grow itself. Off with `crystal.grow-nudge: false`.
- **Shell surface (v2.63.0)** — `PostToolUse` on Bash, `crystal-lint.sh --bash-hook`: the gates above hold Write/Edit/MultiEdit, and a workitem written with `python3`, `sed -i` or a redirect went past them. After a command that names a workitem, every uncommitted workitem whose last change fell inside a shell command of this session — this one, or an earlier one the check never saw — is checked against HEAD by the same rules — the canon, an open sidetrack the change left without a checkbox, `done` with obligations left — and named back to the assistant. Reading a file, a `Write` or `Edit`, another session's change between two commands are not named (v2.109.0; before it, every command that said `workitem` was blocked by an old uncommitted file). It cannot undo the write; it names it before the commit.
- **Conflict copies (v2.107.0)** — a Syncthing conflict copy (`workitem.sync-conflict-*.md`) beside a workitem is named at the next edit of it, with `Edit` or from the shell, and at session start for an active one: two machines edited the crystal, and one of the versions is only in the copy.
- **Backup (git only)** — pre-commit check in the `vdm-git` plugin (and an in-repo equivalent for this dev clone) catches IDE-direct edits that bypass the assistant.

**Canon lint (v2.16.0).** A `PostToolUse` hook validates the *shape* of any workitem written under a crystal root — the gap the completion gate never covered, since that one only fires at the done-transition. The required sections, frontmatter keys, Decision-Log entry format and `Basis:` enum are **derived from `templates/workitem-template.md` at every run**, not hardcoded, so the template cannot disagree with the linter and a translated template keeps working. Scope: non-terminal workitems only — a `done` workitem is a historical record, and retro-fitting it to a newer canon would falsify it. Canon is a **floor**: only *missing* items are reported, so a host repo may add its own frontmatter keys and sections freely. Files imported by `crystal-migrate` carry `crystal-schema: legacy` and get a single "not canon, don't copy this" line instead of a violation list — the mitigation for an assistant inferring a workitem's shape from whichever file happens to sit next to it.

```bash
bash plugins/vdm/scripts/crystal-lint.sh --all           # audit every non-terminal workitem
bash plugins/vdm/scripts/crystal-lint.sh --print-canon   # print the derived canon
```

A `SessionStart` hook (`crystal-hydrate`) lists active workitems so the assistant Reads them before continuing, and names in one line those not in work — `idea`, `draft`, `ready`, `blocked`, `dormant` — holding a promise past due (v2.62.0, every such status since v2.72.0). From v2.77.0 a date something was put off to rings the same way on the day it comes: `deferred-until:` on a crystal not in work, `deferred (deadline: …)` on a sidetrack card, closed crystals included. `crystal-cave` prints the same lines. The text stays under the length the harness delivers whole (v2.111.0): what a loss would cost most comes first, long items are shortened to their condition and date, what is left out is counted, and `crystal-hydrate.sh --full` prints every line. Each active crystal is shown with the step to begin with (v2.112.0): the first step of its `**С чего браться (YYYY-MM-DD):**` block at the top of `## Текущая модель` (`▶`), or, without one, its first open item that waits for no event (`▷`). Non-canonical statuses (anything outside the 4-tier taxonomy after `status-aliases` resolution) surface as audit warnings in `list-open-crystals`, `crystal-hydrate`, and `crystal-cave` for triage. `crystal-cave` additionally reports **structural** canon on a separate axis (v2.19.0) — `⚠ Off-canon shape` for workitems missing required sections/keys/DL fields, and `ℹ Legacy schema` for `crystal-migrate` imports whose shape was never asserted; rows carry the same markers inline. The two axes stay separate because a workitem can have a flawless `status:` and a broken shape, or the reverse. The verdict comes from `crystal-lint.sh --summary` rather than being re-derived, so "off canon" means one thing everywhere. The design document for the suite is itself the first crystal in this repo — `docs/tasks/crystal-design/workitem.md` — serving as a worked example of the format.

### intercom
Central **cross-agent / cross-session message store**. Leave a task brief or note for another repo's agent — or for a future clean session of your own (the common "note to future me" case) — with `/vdm:intercom send <target> <slug>`; list and consume your inbox with `check` / `pickup`. Messages live in a **single machine-level store outside all repos** (`$VDM_INTERCOM_ROOT` → `~/.claude/vdm-plugins.json` `intercom.root` → default `~/.claude/vdm/intercom`), so no repo's history or `.gitignore` is touched. Routing is by **canonical identity from the git remote slug**, not the directory basename — a self-registering registry keeps dir-name / `owner/repo` aliases so any of a project's names resolve to the same inbox. Every message carries an explicit `from`/`to` envelope; `pickup --grow` promotes a brief into a workitem via `crystal-grow`. Checking the inbox is explicit (`/vdm:intercom check`) — an auto-reminder exists but is **off by default** (a message landing mid-session is usually meant for a *new* session; opt in with `/vdm:intercom on`). Supersedes the older per-repo `_outbox/` handoff pattern. **Agent directory (v2.21.0).** The registry also records the names the *user* says — `"vdm"`, `"intercom"`, `"the plugins repo"` — and a one-line description, because nothing derived from a remote URL will ever produce those; a sender addresses any identity / alias / name (`send vdm …`, `resolve 'the intercom agent'`, `directory` to see everyone) and the brief lands in the one canonical inbox. An unresolved or ambiguous target is a **hard stop** with suggestions, not a fresh inbox nobody reads (`--first-contact` overrides). A `SessionStart` hook (`intercom-identity-check.sh`, on by default) registers the mechanical part of every repo deterministically and, until the human part (names + description) is present, tells the assistant to complete it before other work — asking the user once if the names cannot be inferred; once complete it prints one line: *you are `<identity>` — aka …*, so "what's your name?" has an answer. A second remote for the same slug (working clone vs marketplace clone) is confirmed with `register --same-project`; a different project sharing the slug gets its own `intercom.identity`. The negative scenario closes at the moment the user answers: `send '<hint>' <slug> --to <identity>` delivers there and records the hint as that agent's name in the same command, so it resolves directly next time; a `--first-contact` inbox that turns out to be addressed to you under a name you registered later is surfaced at session start and brought home with `claim`. **Closing a brief with its outcome (v2.39.0).** A brief is closed by its outcome reaching the sender, not by being picked up: `reply <slug> --done '<what>' --link <url> --ball '<who — what ⏰ date>'` sends what was done, where, and whose ball it is now to the letter's sender as a `reply-to` link — recipient and link read from the envelope — and archives the brief if it is still pending; it works on an archived brief too, since a brief promoted into a crystal is picked up before the work starts. A bare `pickup` of a brief whose outcome has not gone back prints the `reply` that closes it, and `pickup --grow` prints it as a Next action for the crystal, where the completion gate holds it. **A ball a letter leaves with you (v2.69.0):** `pickup` names an item `<you> — <what>` that no crystal or pending file here holds, and each later session's start line lists such balls from letters picked up in the last 14 days until the home holds them — by the item's text, by the letter's slug, or, for a brief, by its outcome having gone back; `ball-home <letter> '<where>'` marks one that lives elsewhere. **Roles (v2.41.0).** An entry may declare a role, and the directory keeps exactly one: `access-layer`, the agent through which projects reach external systems. Code that needs it asks `role access-layer [--path]` instead of naming that agent or a path on one machine; a role has one holder (`register --role`, `roles add|rm --for`). HQ and hand are not roles here — the access layer answers for them with its own `hq <project root>`. Syncthing conflict copies of an entry (`<id>.sync-conflict-*.json`) are never read as entries, and an unchanged entry is not rewritten (v2.40.5). **One session wakes (v2.42.0).** `send`, `sent` and the `pickup` receipt name the recipient's live sessions on this machine and say which **one** to wake: the one holding the user's last typed turn in that project (`turnOrigin: human` in the harness transcripts, which travel between the user's machines). If that turn is in a session on another machine, nobody is woken here and the letter waits for it; with no turn in the last 12 hours, one session here. `take <slug>` marks a letter taken by this session (`taken:` in the envelope) before work starts; `check` shows it, and `pickup`, `reply` and the wake leave a letter taken elsewhere alone. `release <slug> --note '<what it waits for>'` gives a taken letter back with its reason (v2.61.0): `check` shows the note beside it, `take` picks it up again, and an intercom session's `close` counts it as handled. **Focused sessions (v2.45.0).** A session started with `vdx ai --focused` (`VDX_FOCUSED=1`, read from the session's own process) is deaf to mail: nobody wakes it — it is left out of the live sessions, and a turn the user typed into it is passed over for the one before — and its session-start line names it without an inbox count or a call to `check`; the opt-in reminder and the `memory-scope` start line stay silent there. Letters still arrive and are read when the user asks. **A focused session's topic (v2.66.0).** vdx keeps a focused session's topic as the tmux option `@vdx_topic` (vdx 0.41.0), read here through the session's process environment. The sender judges: `send --topic '<topic>'` marks a letter as on that topic (`topics <agent>` lists them; a `send` without it names them before any wake), and the letter is then that session's alone — the only one woken, by the same quiet-window rule, while other sessions' `take` / `pickup` / `reply` refuse it and `close` does not count it. In the focused session the start line names the topic and counts its letters, and the arrival line names only those. A letter off its topic goes back with `topic <slug> --miss '<why>'`, one on a topic that went past is recorded with `topic <letter> --missed '<topic>' '<why>'`, and `topic-misses` counts both across the store. `topics` prints the `--topic` to copy apart from the session's name, and its line copied whole is read as the topic (v2.115.0). The line that opens a session on a topic, `vdx ai '<checkout>' --focused '<topic>'`, is written by the script: `open-line '<topic>'` for `/vdm:wrap`, and `send` for a deferred letter whose topic no session is on. **An answer goes to the session that asked (v2.70.0).** A letter carries the session that wrote it (`from-session:`), and a reply back to its sender carries that id (`for-session:`). While that session is live here it is the only one woken, focused or not, by the same quiet-window rule; no intercom session is started for it, and other sessions' `take` / `pickup` / `reply` refuse it. On another machine the same holds while its transcript is under 12 hours old. Once it is gone the letter is ordinary. **A question for the user goes the same way (v2.71.0).** `ask <letter> --question '<q>' [--option '<o>']…` sends it to the session that wrote the letter, which puts it to the user in the same turn, in a plain message; the letter waits with a note. With no such session, or with nobody at it (an agent started it and the user has not joined), `ask` exits 3 and names the list at HQ. `answer <question letter> --word '<their words>'` sends nothing unless the words stand as whole words in what the user typed in that session after the question came, and carries the session's id and machine; `check` compares them with its transcript on receipt and binds them to the question (v2.71.1). **Intercom sessions (v2.54.0; called mail sessions before v2.65.0).** A session started with `vdx ai --intercom` (`VDX_INTERCOM=1`) is the project's session for mail: woken at once, ahead of where the user typed last and without the quiet window, with a pointer that says to handle the letter; its start line makes the inbox its work, sends a question for the user through the session that wrote the letter or else to their list at HQ, and leaves code changes for the main session as a crystal; a chain of more than 3 links in a row between intercom sessions is refused (`session: mail` in the envelope). Since v2.58.0 the sender also *starts* the recipient's intercom session — since v2.83.0 in any project with a checkout here, when the vdx is 0.63 or later (before, only where the user switched it on with `intercom.session: true`). `send`, `reply` and `sent` then name `vdx ai --intercom --detach '<checkout>'` instead of a wake. A note to one's own project neither starts nor wakes it. The offer to switch the key on where mail piled up (v2.64.0, with the owner's recorded no and the `mail-candidates` view since v2.68.0) went in v2.82.0, and the key itself in v2.83.0: the owner took it away — a letter is routed by its kind, and vdx's limit of intercom sessions per machine (0.63.0) is the brake; a start past it exits 5 — queued, no error, and the letter waits. The harness's own copy of a plugin repository is never the checkout started (v2.63.1). The intercom session ends itself with `close`: it refuses while a letter nobody took is in the inbox, then runs `vdx ai --close --waiting <n>`, n being the letters it took and left for the user. **Its own notes first (v2.99.0).** Where the project grants commit (`git-guard.assistant`), `close` also refuses while crystal or memory files this session wrote — by its transcript — have no commit, and prints `git add -- <paths> && git-guard-prepare '<subject>' -- <paths>`: no later commit takes them, since each names its own paths. `close --leave-notes '<why>'` closes past a commit a check refused. And the start of every session but an intercom one, grant or not, names notes untouched for a day with no commit, to be committed as they are before anyone writes into them. **An intercom session the user started or joined (v2.78.0).** vdx 0.48.0 marks it with the tmux option `@vdx_stays`, possibly after it started, and leaves it open on `close`. The mark is read when acting: such a session is woken like an HQ session (at once while idle, not while busy or waiting on the user, nobody else in its place), the live list marks it `(idle, mail, stays)`, its start line and `check` say the user is there and a question is asked there, and its letters carry `from-session:` beside `session: mail`, so answers and `ask` find it while the chain limit still counts the link. **A mention gone stale (v2.75.0).** A session says "I wait for your word on X", another takes X, and the sentence stays on the user's screen as a question nobody is asking. The time of a session's last answer in its transcript is compared with the time in the letter's `taken:` mark, with nothing stored: `take`, `pickup` and `reply` print each session on this machine whose last answer named the letter before that mark, with the pointer to send it, at once when it is idle, quiet window or not; a busy session or one on another machine hears as one line with the next message there. The session says so in one line. **HQ sessions (v2.73.0).** A session started with `vdx ai --hq` (`VDX_HQ=1`, read from the process) takes the sheet and what comes from outside. While one of a project lives on this machine, that project's ordinary session is a working one: no `[comms]` lines, inbox count, 📤, ⏳ or ⏰ of crystals, and the arrival line names only answers to its own letters; rules, guards and the list of active crystals stay. Asked at every hook with nothing stored (`lib/hq-session.sh`, one `ps` at most, none where the session is alone in its project), so it may start or close mid-work. Without an intercom session the HQ session is the one woken and the ordinary ones are not; the live list marks it `(idle, hq)`. A focused session loses `[comms]`, ⏳ and ⏰ too while the HQ session lives, and gets them back without one (v2.74.0); an intercom session keeps what it had. **An HQ session's letters are its work (v2.76.0).** It answers the user's message, then in the same turn takes each letter and handles it; the user is asked only where the answer needs their decision, in that session, in words, with a recommendation, never with a command to run. Its start line (👑) counts what waits for it and says "check now". It is woken at once when idle, with no 15-minute window, and not while busy or waiting on the user. A letter from the project to itself with no `session: mail` is a note for its next working session: it wakes nobody, and the HQ session neither counts nor names nor archives it. One an intercom session wrote carries the field, wakes the HQ session and is its to take. **Other machines (v2.53.0).** The session-start line names the machine, and when no session is live here `sent` / `send` say where one was last active and that it cannot be woken from here.

### wrap
The check before leaving for a clean session — `/clear`, closing the terminal, or clean-vs-`/compact`. Runs on `/vdm:wrap [next goal]` or on the user's own phrasing («можно в чистую сессию?», «ничего не потеряется?», «дай handoff»). One snapshot call (git, `intercom.sh check`, `list-open-crystals.sh`); a sweep of the chat over seven classes — decisions and the user's words, the assistant's recommendations, open questions, promises with dates, **the user's own step announced in the chat** («I'll read it carefully», v2.56.0), lessons, facts obtained with effort — each checked by grep, not memory, with its date and addressee (the user's own sentences by `owner-remarks.py`, which reads them from the session's transcript and prints those no file holds, v2.117.0), and written to its home (Decision Log, Next actions, memory, intercom note) **without asking whether to**: a question in the last turn before `/clear` is itself what dies. The next goal goes to its crystal's `## Текущая модель`, to a new crystal at `status: ready`, or to a note to self. A note to self is ordered by the cost of missing — a deadline within two days or a letter to someone above the user first, the routine after — and every item it names keeps its date; a move bound to a time or an event keeps its condition («с утра 22.10») instead of «first», and `pickup` of a note to yourself prints the local time beside it (v2.57.0); the answer opens with «Ближайшее у тебя:», the user's own nearest moves. Then **one** commit, last, and a start phrase that names the slug and nothing else: the first step is in the crystal's «С чего браться», which wrap rewrites before the commit (v2.112.0). No hook and no gate: every item becomes something an existing mechanism already holds. Built from ~45 of the owner's asks in 10 projects (2026-09-03…30); decisions in `docs/tasks/wrap-skill/workitem.md`. **Since v2.59.0** the assistant runs it on its own before proposing to leave into a new conversation (a restart after a plugin update, `/clear` after a commit). An eighth class covers a promise bound to an event («I'll delete them once all 30 have arrived»): it becomes an item with `when: <event>; check: <command>`, and the session-start line of `crystal-hydrate` prints every open `when:` item of an active crystal on a line of its own. **Since v2.79.0** `/vdm:wrap --clear` is for ending the day: it hands over no start phrase at all, not even a bare one. Every chat-only item goes to the crystal the work belongs to, whether or not the session named it; if none fits, to a new crystal at `in-progress`; if the project has no crystals, to a note to self. A crystal that received an open step goes `in-progress` so that the start line lists it, or keeps its status with `deferred-until:` when it should come back on a date. The answer is the verdict and the commit line. **Since v2.102.0** a wait whose time is known, or a promise to say so if something breaks, gets a letter to the project itself for that time (`intercom send … --at`), and the item names it: `letter: <slug>`. The session start then says when the item is checked instead of «nothing watches it», `list-open-crystals.sh --waits` in the snapshot names the waits of the coming week that no letter watches, and a promise to a person without one is not «Можно» yet. **Since v2.120.0** `/vdm:wrap --done` closes a focused session's work: the reply ends with whether the session can be closed and, a line per thing left, whose it is, where it is written, what brings it back and when, and whether that needs the user. The assistant runs it unasked, in the turn the work ends; the session-start line of a focused session says so, except where an agent started it and the user has not joined. «It will come up» is read from the disk: `list-open-crystals.sh --surface <slug>` names, for every open item of a crystal, what raises it — a letter with a time, a date, the crystal in work — or says that nothing does; such an item gets a date or a letter first. **Since v2.121.0** there is no start phrase where the start of a session reminds by itself: the user named nothing as next, and every step left is a dated item in the files `vdm-comms` reads. `list-open-crystals.sh --surface <file>` says from what day a start reminds of each — a week before its date — and one line of the answer repeats it. The phrase stays while a step is held by a crystal or a note, or sits in another project's list.

### brainstorm
Thinking a question through before doing anything about it. Runs on `/vdm:brainstorm [question]` or on the user's own phrasing («через brainstorm», «думай шире», «а есть решение лучше?»). Six steps: nothing changes on the subject until the user decides, while the rest of their turn is still answered; the assistant collects the facts itself and opens with what is established; it names the need behind the question, because the best option often removes the need; it lays out at least three options that differ in kind, with a recommendation, the smallest one that answers the need being the default; it puts the user's decisions to them as numbered questions with a recommended answer, only those whose prerequisites are settled; and it writes every answer into the crystal the work belongs to — Decision Log, `## Текущая модель`, Next actions — growing one first when there is none. Said with «grill», the questions run until no decision is left assumed. One file, no hook and no gate. Built from ten requests in eight projects (2026-09-27…11-05); it replaces a framework command of the same name, whose personas and tool servers never ran. Decisions in `docs/tasks/retire-superclaude/workitem.md` (**v2.80.0**).

### guard (vdm-git plugin)
Prevents Claude from running `git commit` and `git push` without explicit user permission. All other git operations (merge, rebase, status, diff, etc.) are allowed freely, with one condition below.

**Another session in the same tree (v2.45.0)**: `git stash` (all but `list`, `show`, `pop`, `apply`), `git reset --hard` and a `checkout` / `restore` of the whole tree are refused while another live session on this machine works in that tree — they would take its uncommitted files too. The refusal names the session and the ways out: a scratch copy, a reset by file name, a worktree. A session alone in its tree is not stopped.

**Hook (automatic)**: On every prompt, displays a reminder that commit/push are blocked. When Claude attempts a blocked command, it acknowledges the block, suggests a commit message, and waits for confirmation.

**Skill (manual `/vdm-git:guard`)**: Pre-commit review — checks branch, staged files, recent history, and runs safety checks (no secrets, intentional changes) before asking user to confirm or abort.

**A project that grants commit or push (v2.30.0)**: `git-guard.assistant` in `.claude/vdm-plugins.json` — `["commit"]`, `["push"]` or both — lets the assistant do it itself in that project, named project by project at the user's word. It is read from the **committed** file only (`git-guard-prepare --grant`), so an edit nobody committed grants nothing, and a commit that changes the key is always handed to the user as a line: the grant appears only after the user's own run. With commit granted, `git-guard-prepare` runs the line it built — every check included — and prints `committed <sha> <subject>`; a raw `git commit` stays blocked. With push granted, a plain `git push` goes through — options from a short allow-list (git takes prefixes of long options, so a deny-list would pass `--forc`), a configured remote by name, plain refspecs, the push as the only command of the call (v2.30.1: what runs beside it runs after the hook read the repository); a force, a deletion, a URL or path, a redirect, `GIT_DIR` in the environment, or a repository whose config mirrors or forces do not. A commit touching vdm-plugins.json at all goes to the user as a line. Nothing marks such a commit as the assistant's. Behind it, a survey of both machines over 30 days: 1614 lines and 490 pushes pasted by hand, 97% of the lines in repositories only the owner commits to, and 47 lines dead on "paths changed" in the minutes between prep and run.

**Commit message format**: `[+]` new feature, `[-]` bugfix, `[*]` other change, brief imperative. **The subject has a ceiling (v2.18.0)**: `git-guard-prepare` refuses a first line longer than `git-guard.subject-max` in `.claude/vdm-plugins.json`, else 72 characters (counted as characters, not bytes), and names where the detail goes — `PROJECT_CHANGELOG.md` when the project keeps one. A ceiling in words did not hold: with no rule of its own, a project's `git log` is the sample, and every long subject licensed the next.

**A look without a line (v2.25.0)**: `git-guard-prepare --check [-- <path>...]` runs the checks a prep makes and prints what it prints — the documents a commit may leave behind in full, past `+N more` — but writes nothing, and a line still waiting stays as handed off; without paths it checks that line's. Before it, the only way to see the warnings again was `--supersede`, which kills the handed-off line.

**Where to start, left stale (v2.43.0)**: a crystal may open with a `**С чего браться (YYYY-MM-DD):**` block, whose first step the session start prints as the crystal's own word. When a commit brings a new Decision Log entry, or closes or drops the item of a step of that block, and the block is as in `HEAD`, `git-guard-prepare` warns: the crystal, what changed, the step the next session would be told. It never refuses; a new date in the block says the order was read and stands. Silent for a new item or sidetrack, an item that is no step, a crystal without the block, a closed one. Off with `crystal.enabled: false`.

**A line taken back (v2.42.0)**: `git-guard-prepare --withdraw '<reason>'` retires the line still waiting and prepares nothing — for when the user said not now, or another session leads that step. The line and its short call then answer with the reason, the index stays as it is, and the reminder stops asking for it.

**A flag is no subject (v2.41.1)**: a flag the installed version does not know is refused instead of becoming a commit line named after it.

**The short call (v2.22.0)**: besides the full commit line, `git-guard-prepare` keeps the same commit as a script with a short name, called as `sh ~/.local/state/vdm-git/sh/<token>.run-on-<machine>.sh`. The message-file check and the path list are inside, the script runs from the right directory, and it removes itself once run. The directory in `/tmp` must be the user's own, checked both when the script is written and when the call is named (v2.22.1). The full line is handed off first. While it waits, the reminder tells the assistant on every turn to end with the short call, so a line buried far up the conversation does not have to be found. `git-guard-prepare --pending` prints it again. **Where the lines live (v2.26.0):** the message files and short calls sit in `${XDG_STATE_HOME:-~/.local/state}/vdm-git` (mode 700), not under `$TMPDIR` and `/tmp`, which macOS cleans after three days — a line held for five days had died overnight. The helper does that cleaning itself: another session's line unused for 30 days is retired. A line that dies says why — replaced, already committed, expired — from a record the helper leaves; with no record, its message file was deleted outside git-guard, and `--pending` (exit 4) and the reminder name such a lost line.

**The line checks its paths when it runs (v2.23.0)**: a pathspec commit takes its paths from the working tree, so an edit made after the prep and staged by nobody — a parallel session's, say — used to go in under the line's message. The prep already refused that divergence; the line now repeats the check right before `git commit`, prints a `--stat` of the paths that changed, and commits nothing. An edit meant for the commit rides with it once `git add`ed, and the same line then runs. An edit someone else staged still rides in; the detector reports it on the next prep.

**The index is shared, the commit is not (v2.37.0)**: where commit is granted, the prep requires the list of paths — `git-guard-prepare '<subject>' -- <files>` — and refuses without one, since the index may hold what another session staged; a merge or a cherry-pick is committed with `--whole-index`. The outcome is printed first and after the commit, so `| head` cuts neither. A line waiting for the user refuses when anything but this session staged one of its paths anew; the session's own `git add` still rides with it, seen by the `git-guard-own-stage` hook.

**A conflict copy beside a file of the commit (v2.39.0)**: two sessions on two machines edit one file, Syncthing keeps one version and lays the other beside it as `*.sync-conflict-*`. The prep and `--check` refuse while such a copy lies beside a file the commit takes, name both, and say how to bring HEAD, the file and the copy together before the copy is deleted. A copy beside any other file stops nothing. A short call cut short by a signal says whether its commit was made instead of "already committed".

**During a merge or a cherry-pick (v2.24.0)**: git refuses a partial commit while `MERGE_HEAD` or `CHERRY_PICK_HEAD` stands, so the helper prints the line without paths — the whole index — when the index holds nothing but the listed paths, and refuses with the extra paths named otherwise. A line without paths checks, when it runs, that the index is still the one the prep saw.

**A step before the commit (v2.27.0)**: where a hook is assigned to the git event `pre-commit-line` (`hook.<name>.event = pre-commit-line` in git config), the line runs `git hook run --allow-unknown-hook-name --ignore-missing pre-commit-line &&` after its message-file check and before its drift check and the commit, in every form and in the short call. On machines whose `.git` travels by Syncthing the owner's vdx profile assigns a step that waits for the other machine's tip of the branch: two commits on one parent, one from each machine, are not merged and one drops out of the branch. The plugin names only the event; what runs on it is the machine's wiring. The prep asks `git hook list` once: with no hook assigned, or a git without config hooks, the line is as it was, byte for byte. A step that exits non-zero stops the line before anything is committed.

### `vdx` — Lifecycle Interface (optional, from another repository)

Listed in this marketplace, developed in [VoDmAl/vdx](https://github.com/VoDmAl/vdx) (its `plugin/`
directory): the `vdx` lifecycle CLI's MCP server, its skills, and a `SessionStart` check of how the agent
is launched in a project. Nothing of it lives in this repository; its releases and versions are vdx's.

## Installation

### Claude Code

```bash
# Add marketplace
claude plugin marketplace add VoDmAl/ai-dev-plugins

# Install core workflow (docs-sync, learn, changelog)
claude plugin install vdm@vodmal --scope user

# Install git safety (optional)
claude plugin install vdm-git@vodmal --scope user

# Install meetings & correspondence discipline (optional)
claude plugin install vdm-comms@vodmal --scope user

# Install the vdx lifecycle interface (optional; built in VoDmAl/vdx)
claude plugin install vdx@vodmal --scope user
```

### Qwen Code

```bash
qwen extensions install VoDmAl/ai-dev-plugins
# Select "vdm" when prompted
```

**Limitations**:
- Qwen Code treats the entire repo as one extension — only one plugin can be installed at a time
- `git-subdir` source type is not supported, so the marketplace selection of `vdm-git` will fail
- `qwen-extension.json` at repo root exposes core skills (`vdm`) directly
- `vdm-git` (guard) is **not available** in Qwen Code

<!-- TODO: Remove qwen-extension.json workaround when Qwen Code adds git-subdir + multi-plugin support -->

## How the Skills Work Together

**`vdm` plugin:**

| Aspect | docs-sync | docs-distill | learn | changelog |
|--------|-----------|--------------|-------|-----------|
| Layer | **Fragments** (accumulate) | **Synthesis** (must be rebuilt) | Technical knowledge | History |
| Focus | All project `.md` docs | Docs declaring `covers:` | `docs/llm/` | `PROJECT_CHANGELOG.md` |
| Audience | Users, stakeholders | Anyone asking "how does this cohere?" | LLMs, developers | Project history |
| Trigger | Code changes, before completion | **Drift** (synthesis older than its inputs); crystal harvest on cut | Knowledge capture | Significant changes |
| Content | Product capabilities | The current whole — rewritten, never appended to | Technical patterns | Change summaries + refs |

`docs-sync` and `docs-distill` never contend for the same moment: one fires per change before completion, the other on a *state* that persists until it's cleared.

**`vdm-git` plugin:**

| Aspect | guard |
|--------|-------|
| Focus | `git commit` / `git push` |
| Audience | Developer safety |
| Trigger | Every git commit/push |
| Content | Pre-commit review |

**Typical workflow:**
```bash
# After implementing a feature
/vdm:docs-sync              # Update user-facing docs in docs/features/  (fragment)
/vdm:docs-distill           # Rebuild the summary view the feature just aged  (synthesis)
/vdm:learn "Pattern I used" # Capture technical knowledge in docs/llm/
/vdm:changelog              # Add compact entry to PROJECT_CHANGELOG.md
```

## Project Structure Requirements

This plugin expects projects to have:

```
your-project/
├── docs/
│   ├── features/     # Product documentation (user-facing)
│   │   ├── feature-a.md
│   │   └── feature-b.md
│   └── llm/          # Technical documentation (dev-facing)
│       ├── patterns.md
│       └── architecture.md
└── ...
```

**If this structure doesn't exist**, Claude will propose creating it when starting feature work.

## How It Works

### Automatic Hooks

Each plugin installs its own hooks that run on **every prompt**.

Since v2.1.1, `changelog` and `docs-sync` reminders **stay silent on a clean working tree** — no uncommitted changes means nothing to remind about. `learn` and `git-guard` remain proactive by design (capture moments / safety gate).

Since v2.2.0, every hook is **configurable per project** — see [Configuration](#configuration) below.

**docs-sync pairs:**
```
[docs-sync] 📋 2 document(s) name what the uncommitted code removed or rewrote, and did not change with it:
  - docs/setup.md — `old_option`, `--legacy-auth`
  - docs/api.md — @see in src/api.ts
Read each before the commit: a line that is now wrong goes into the same commit.
This finds pairs, not contradictions inside one document — for those, a full pass: /vdm:docs-sync
```

**learn reminder:**
```
[learn] 💡 After resolving issues or discovering patterns...
```

**changelog reminder:**
```
[changelog] 📋 After completing significant work...
```

These hooks remind Claude about documentation, knowledge capture, and change tracking without requiring manual invocation.

### Skill Protocol (`/vdm:docs-sync`)

When invoked, the skill performs deep discovery:

1. **Discovery** — Detect changed files, map all `.md` docs, extract `@see` references, keyword matching
2. **Relevance scoring** — Rank docs by priority (direct references → keyword matches → thematic → general)
3. **Concrete output** — Actionable checklist: "in file X, section Y doesn't reflect change Z"

### Feature Detection

When working on code, Claude announces the detected feature:

```
📋 Feature: /remind → docs/features/reminder.md
   Key files: Commands/ReminderCommand.php, ReminderTrait.php
```

### Completion Flow

Before declaring work complete, Claude will:

```
✅ Implementation complete
✅ Tests passing
📝 Next step: Update docs/features/reminder.md

Proposed documentation changes:
- Usage section: Added --priority parameter
- Changelog: 2026-01-15: Added priority flag

Proceed with documentation update?
```

### Code-to-Docs Linking

The plugin encourages bidirectional links using `@see` annotations:

**In code:**
```php
/** @see docs/features/reminder.md */
class ReminderCommand extends UserCommand
```

**In documentation:**
```markdown
## Implementation
- `Commands/ReminderCommand.php` — Main command logic
```

## Templates

The plugin includes templates for consistent documentation:

- `templates/feature-template.md` — For `docs/features/` files
- `templates/llm-template.md` — For `docs/llm/` files
- `templates/synthesis-template.md` — For a synthesis document (the `docs-distill` tier)
- `templates/changelog-template.md` — For initializing `PROJECT_CHANGELOG.md`

## Behavior Summary

| Scenario | Claude's Action |
|----------|-----------------|
| Product capability change | Update `docs/features/`, require before completion |
| Refactoring (tests pass) | Add changelog entry only |
| New feature | Create `docs/features/{feature}.md` from template |
| No docs structure | Propose creating `docs/features/` and `docs/llm/` |

## Configuration

Since v2.2.0 every reminder hook is configurable per project via `.claude/vdm-plugins.json` (or `.qwen/vdm-plugins.json` for Qwen Code).

### Quick disable / enable via skill subcommands

Each skill accepts subcommands as the first argument — no manual JSON editing required:

```bash
/vdm:learn off          # disable learn reminder in this project
/vdm:changelog quiet    # changelog: fire only on strong signals
/vdm-git:guard silent   # silence the git-guard reminder text
/vdm:docs-sync proactive  # look on every prompt, no throttle (still silent without a pair)
/vdm:learn config       # show current config for this section
/vdm:learn reset        # restore defaults for this section
```

Recognized subcommands: `off` / `disable`, `on` / `enable`, `proactive`, `conditional`, `quiet`, `silent`, `config` / `status`, `reset`.

### Config file shape

```json
{
  "learn":      { "enabled": true,  "mode": "proactive" },
  "changelog":  { "enabled": true,  "mode": "conditional" },
  "docs-sync":  { "enabled": true,  "mode": "conditional" },
  "git-guard":  { "enabled": true,  "mode": "proactive" }
}
```

Sections may be partial — missing keys fall back to defaults. Missing sections fall back to defaults entirely.

### Modes

| Mode | When the reminder fires |
|------|-------------------------|
| `proactive` | Every prompt, unconditionally — no throttle |
| `smart` | Working tree has changes **and** both throttle windows have elapsed |
| `conditional` | Only when working tree has changes (modified, staged, or untracked) |
| `quiet` | Same as `conditional` today; fase 3 will tighten further |
| `silent` | Never (synonym for `enabled: false`) |

### The throttle window has two axes

`smart` reminders keep two windows, and an emit needs **both** to have elapsed:

| Key | Unit | Default | What it prevents |
|-----|------|---------|------------------|
| `<section>.throttle` | seconds | 600 | repeating inside a short wall-clock window |
| `<section>.throttle-turns` | prompts | 5 | repeating on consecutive prompts |

(`crystal` uses `capture-throttle` / `capture-throttle-turns`.)

The second axis was added in `vdm` 2.31.0 because the first one alone has a
profile it fails on, and it is a common one: **a person who spends longer than
the window thinking about each prompt clears it on every turn**, so the hook
fires on every turn. Measured in the field before the fix — six hooks, 4326
bytes on every single prompt; after — 7056 bytes across six prompts, a 3.7×
reduction on the same profile.

A value you have already set still means **seconds**; the turn budget is
additive, and "stricter wins" is what makes it safe to add without touching
anyone's configuration.

### Defaults

| Plugin | Default mode | Reasoning |
|--------|--------------|-----------|
| `learn` | `proactive` | Knowledge-capture moments are easy to miss |
| `changelog` | `conditional` | Nothing to changelog when tree is clean |
| `docs-sync` | `conditional` | No diff → no docs to flag |
| `distill` | `smart` | Fires only on real drift (a synthesis older than an input it covers), throttled to 30 min. Silent in a project with no synthesis tier — see [docs-distill](#docs-distill) |
| `git-guard` | `smart` | Was `proactive` with no throttle at all until `vdm-git` 2.14.0 — the only reminder in the suite built that way, and it spent 1601 bytes on **every** prompt in any dirty repository. The blocking `PreToolUse` guard is untouched; that is the part that actually stops a bad commit. Since 2.21.0 it is silent on a tree where only the assistant's notes changed — a crystal's files, `.claude/memory/` — since those ride with a work commit of the session that wrote them. Since 2.34.0 its text under a commit grant says so: no later commit takes another session's notes, and notes left untouched for a day are named at session start (`vdm` 2.99.0) |

### Important note about `git-guard`

The config controls only the **UserPromptSubmit reminder** (the visible text). The **PreToolUse blocking hook** that intercepts `git commit` / `git push` is intentionally not configurable — it remains active even with `git-guard.enabled = false`. To fully disable the safety guard, uninstall the `vdm-git` plugin.

## Project CLAUDE.md Integration

For maximum reliability, add this rule to your project's `CLAUDE.md`:

```markdown
## Documentation Sync

**ALWAYS update docs/features/** when changing user-facing behavior:
1. Before declaring any task complete, identify affected `docs/features/{feature}.md`
2. Update documentation to reflect current product state
3. Add changelog entry with date

Invoke `/vdm:docs-sync` for full documentation protocol.
```

This ensures Claude treats documentation as part of Definition of Done even if the hook reminder is missed.

### Recommended CLAUDE.md Rules

Add to your critical rules section:

```markdown
- **Documentation is Definition of Done** — Never complete user-facing changes without updating `docs/features/`
- **Invoke /vdm:docs-sync** — Run before completing feature work for full protocol
```

## Namespaces

Three plugin namespaces:

**`vdm`** (core):
- `vdm:docs-sync` — documentation synchronization
- `vdm:learn` — knowledge integration
- `vdm:changelog` — project change tracking

**`vdm-git`** (optional):
- `vdm-git:guard` — git safety guard (commit/push protection)

**`vdm-comms`** (optional):
- `vdm-comms:meetings` — the contract over a meetings tree
- `vdm-comms:index` — the generated registry, series lists and track pointers
- `vdm-comms:letters` — the communications skill: what an outgoing text carries and what stays out
- `vdm-comms:pending` — who owes what, by when; the live `signals/now.md` built from the same items

## changelog Skill Quick Reference

```bash
# Auto-invoke after completing work
/vdm:changelog   # Claude will detect change type and create entry

# Entry types with emoji:
# ✨ FEATURE - new user-facing functionality
# 🐛 BUG     - bug fixes
# 🔧 TOOLING - infrastructure, CI/CD
# 🏗️ ARCH    - architectural decisions
# 📝 DOCS    - documentation restructuring
# ⚡ PERF    - performance improvements
# 🔒 SEC     - security fixes
```

See `plugins/vdm/skills/changelog/SKILL.md` for full documentation.

## learn Skill Quick Reference

```bash
# Auto-detection (most common usage)
/vdm:learn "Database migration deleted prod tables"   # Problem → root cause
/vdm:learn "Found caching pattern for API calls"      # Discovery → document
/vdm:learn "All errors must use RFC 7807 format"      # Standard → systematic

# Manual override when needed
/vdm:learn "Complex issue" --force-problem
/vdm:learn "New pattern" --force-discovery
/vdm:learn "New rule" --force-standard
```

See `plugins/vdm/skills/learn/SKILL.md` for full documentation.

## Development

This repo carries deterministic gates that enforce structural invariants the project has chosen to hold. Each gate is a script with a remediation message — shell, except the PII gate's scanner; CLAUDE.md describes the rule, the gate enforces it. See `docs/llm/soft-guidance-vs-deterministic-gates.md` for why we layer rules and gates rather than relying on either alone.

### Activate the dev hooks

After cloning, run once:

```bash
git config core.hooksPath .githooks
```

If you forget, a SessionStart hook in `.claude/settings.json` prints a one-line `[vdm-dev]` reminder at the top of each Claude Code session in this repo. The warner is **idempotent and warn-only** — it never modifies your `.git/config`. To opt out, point `core.hooksPath` somewhere else (e.g. `git config core.hooksPath .git/hooks`); the warner only stays quiet when it's exactly `.githooks`.

The PII gate (below) runs `scripts/pii-scan.py` through `uv`, which installs the scanner's two dependencies into its own cache on the first commit. Install it once per machine:

```bash
brew install uv
```

### Pre-commit gates

`.githooks/pre-commit` runs the relevant gate for whatever you've staged:

| Gate | Script | Triggers when |
|------|--------|---------------|
| lib-sync | `scripts/check-lib-sync.sh` | any file under `plugins/{vdm,vdm-git}/lib/**` is staged |
| version-bump | `scripts/check-version-bump.sh` | any file under `plugins/X/**` is staged (bump check) **and** unconditionally (marketplace ↔ plugin.json parity) |
| skill-paths | `scripts/check-skill-paths.sh` | unconditionally — user-time files must not reference `plugins/X/<subdir>/` (use `${CLAUDE_PLUGIN_ROOT}/...` instead), and must quote the root where a command invokes it |
| crystal | `scripts/check-crystal-completion.sh` | any `docs/tasks/**/workitem.md` (or flat `docs/tasks/*.md`) is staged with frontmatter `status: done` and unchecked `- [ ]` items remain |
| crystal-canon | `plugins/vdm/scripts/crystal-lint.sh --staged` | any staged workitem whose shape does not match the canon derived from `templates/workitem-template.md` (non-terminal tier only) |
| gate red-tests | `tests/gates.test.sh` + `tests/gates-harness-isolation.test.sh` | a gate script or the harness itself is staged (~15s) |
| harness asserts | `tests/harness-asserts.test.sh` | any test file is staged — every suite's `says_not` / `expect_not_says` is run against an empty haystack and must FAIL there: "does not mention X" is true of nothing, so a negative check on an output that came back empty passes whatever the code did (~1s) |
| hook fail-closed | `tests/hook-fail-closed.test.sh` | a blocking hook the plugins ship, or `lib/gate-guard.sh`, is staged (~5s) |
| hook commands | `tests/hook-commands.test.sh` | same trigger — every `hooks.json` command run through `/bin/sh -c` from a plugin root with a space (~15s) |
| hook index writes | `tests/hook-index-writes.test.sh` | same trigger — every `hooks.json` command run against a stat-dirty fixture must leave `.git/index` untouched; RED: each `GIT_OPTIONAL_LOCKS` guard, cut out of a copy, makes some hook write (~20s) |
| broken pipe | `tests/broken-pipe.test.sh` | same trigger — every `hooks.json` command on a 300 KB payload with SIGPIPE ignored, each place that once printed `write error: Broken pipe` beside a correct result, and a source pass: no function of the suite is piped into a reader that stops early (~40s) |
| write checks | `tests/crystal-lint.test.sh` + `tests/crystal-lint-bash.test.sh` + `tests/shell-syntax-check.test.sh` | same trigger — the suites of the write checks (the canon gate on PreToolUse since vdm 2.49.0, the rest on PostToolUse; the shell surface since vdm 2.63.0), which no gate ran before vdm 2.36.0 (~5s) |
| snippet red-tests | `tests/githook-snippets.test.sh` | anything under a plugin's `skills/` is staged — the git-hook blocks a SKILL hands to a user's own pre-commit, read out of the SKILL and run against fake installs (~5s) |
| shell-syntax | `plugins/vdm/scripts/shell-syntax-check.sh --staged` | unconditionally — every staged shell file must parse under the interpreter it will meet (the shebang's; for bash also the PATH one), and a sh or bash file may not name a variable right against a non-ASCII character; read from the staged blob |
| owned suites | `scripts/suites-for.sh` → `tests/<name>.test.sh`, plus `tests/suite-wiring.test.sh` | a staged file under a plugin's `scripts/`, `lib/` or `bin/` runs the suite it is named after (`intercom-common.sh` → `intercom`, `fffd-precommit-check.sh` → `fffd`), and a staged suite runs itself. A suite cut into parts is run whole: every suite that sources `tests/<name>-setup.sh` runs with `<name>`, and with a change to that fixture. `suite-wiring` runs on every commit (~1s) and fails if any suite under `tests/` has no trigger at all — until 2026-09-25, nine of twenty-one had none. Each suite runs once per commit, however many gates name it |
| git path lists | `tests/git-path-lists.test.sh` | unconditionally — every path list a script under `plugins/*/{scripts,lib,bin}/`, `scripts/` or `.githooks/` reads from git is read with `-z` and turned back into lines in the C locale. In line form git quotes any name with a byte outside ASCII, and the quoted form is no path; raw, a name that is not UTF-8 makes macOS `tr` stop in a UTF-8 locale. The same defect was fixed in three places before this check existed (~0.1s) |
| pii | `scripts/pii-gate.sh index`; its other half, `scripts/pii-gate.sh message`, runs from `.githooks/commit-msg` | unconditionally, before the suites run — what the commit adds, its message and its signature name no person, no work identifier and no agent. Red tests `tests/pii-scan.test.sh` (~20s) when the scanner, the wrapper or either hook is staged (~1s) |
| suite runner | `scripts/run-suites.sh` + `tests/run-suites.test.sh` | the suites every gate above names are queued and run side by side after the last gate, each with a TMPDIR of its own; a passing suite prints its summary line, a failing one everything it printed. The runner's own suite runs first, directly, when the runner or the hook is staged — a runner that swallowed a failure would turn every gate behind it green |

The suites no longer run one after another (2026-09-26): eighteen of them took 89 s one at a time and 30 s side by side in the same measurement, at load 12–45 on 8 cores. The queue starts in the order the gates name the suites, so the long ones are named early.

The timings in the table are rough figures for an idle machine. Under load they multiply: at load 40–70 on 8 cores a process launch costs ~13 ms instead of ~1 ms. A gate's cost is pinned by counting launches, not seconds. `tests/gates.test.sh` → *gate cost* grows the tree by 20 docs, 10 user-time files and 5 lib files, and asserts that `check-skill-paths` and `check-lib-sync` start the same number of processes as before. Until 2026-09-25 `check-skill-paths` ran two `grep`s per (file, doc) pair, ~2100 processes a run, and the pre-commit took minutes.

All of them can be run manually:

```bash
bash scripts/check-lib-sync.sh             # 0 = clean, 1 = drift report
bash scripts/check-version-bump.sh         # 0 = bumped + in parity, 1 = drift
bash scripts/check-skill-paths.sh          # 0 = clean, 1 = dev-path leak found
bash scripts/check-crystal-completion.sh   # 0 = clean, 1 = workitem done with open items
bash plugins/vdm/scripts/crystal-lint.sh --staged   # 0 = clean, 1 = staged workitem off-canon
bash plugins/vdm/scripts/shell-syntax-check.sh --staged   # 0 = clean, 1 = a staged script does not parse
bash tests/gates.test.sh                   # red-tests all of the above (~15s)
bash tests/harness-asserts.test.sh         # every suite's negative assertion fails on an empty haystack
bash tests/suite-wiring.test.sh            # every suite under tests/ has a gate that runs it
git diff --cached --name-only -z | LC_ALL=C tr '\0' '\n' | bash scripts/suites-for.sh   # which suites own what you have staged
bash tests/git-path-lists.test.sh          # every path list from git is read with -z, in the C locale
bash tests/shell-syntax-check.test.sh      # the parse check after a write: the bash 3.2 incident, extglob, which interpreter
bash tests/intercom.test.sh                # agent directory + name resolution, against a scratch store
bash scripts/run-suites.sh $(bash scripts/suites-for.sh plugins/vdm/scripts/intercom.sh)   # the whole intercom suite: that file and its parts, side by side
bash tests/docs-pairs.test.sh              # the docs-sync pairs: a name every document uses links nothing; a flag only beside its own command; old side of code only; data gives no names; the search has a deadline; no commit
bash tests/crystal-capture-reminder.test.sh # capture reminder: throttle before scan (proven via a find shim), capture-exclude
bash tests/crystal-stop-reminder.test.sh   # Stop reminder: the user's status line, its paths, no 📌 and no tree walk
bash tests/crystal-grow-nudge.test.sh      # grow nudge: plan shape, "this session wrote no workitem" (Bash too), once per conversation, additionalContext
bash tests/reply-check.test.sh             # the final reply: a bare number whose key is named, a label where the user's word is asked, a waiting question named by its number or “above”, and what is silence; none — no process
bash tests/gates-harness-isolation.test.sh # the gate harness must not write into the commit that runs it
bash tests/hook-fail-closed.test.sh        # blocking hooks with python3 stripped from PATH: block in scope, silent out of it
bash tests/reminder-throttle.test.sh       # the two-axis reminder window, and the hooks that print a measurement instead of a verdict
bash tests/reminders-dispatch.test.sh      # the six vdm reminders composed into one ranked section; deadline, crash, plugin-cache silence
bash tests/hook-commands.test.sh           # hooks.json commands as the harness runs them, from a plugin root with a space: start, agree with a plain root, still block
bash tests/hook-index-writes.test.sh       # no hook rewrites .git/index (git status refresh); a guard cut out of a copy must go red
bash tests/broken-pipe.test.sh             # a correct result is not printed beside "write error: Broken pipe"; BP_ROOT=<dir> runs it on another copy
bash tests/githook-snippets.test.sh        # vdm-git's pre-commit snippets as pasted: registered clone over an abandoned one, no guessing between two
bash scripts/pii-gate.sh index             # 0 = clean, 1 = what is staged would publish a person, a work identifier or an agent
bash tests/pii-scan.test.sh                # the PII gate against fixture address books and a fake Jev (needs uv)
```

**lib-sync.** The two plugins ship duplicated copies of `lib/config-path.sh` and `lib/config-read.sh` (each plugin must be self-contained for independent installation). The check normalizes the cross-reference comments that name the opposite plugin (`plugins/vdm/lib` ↔ `plugins/vdm-git/lib`); everything else must match byte-for-byte. A GitHub Actions workflow running the same check on PRs is planned but not yet wired up (the file `.github/workflows/lib-sync.yml` was blocked by a local security hook during a prior commit).

**version-bump.** Two independent checks:

1. *Bump check (conditional).* Any change inside `plugins/X/**` requires a new version in `plugins/X/.claude-plugin/plugin.json` (compared via `git show :path` vs `git show HEAD:path`). The check accepts any version difference — choose semver level appropriate to the change (PATCH for fixes, MINOR for new behavior, MAJOR for breaking).
2. *Marketplace parity (unconditional).* For each plugin, the `plugins[].version` field in `.claude-plugin/marketplace.json` must equal the `version` in `plugins/X/.claude-plugin/plugin.json`. Catches the case where one is bumped without the other — the marketplace catalog must always advertise what plugin.json actually ships.

Always pair the bump with a `PROJECT_CHANGELOG.md` entry.

**skill-paths.** Lints `plugins/*/skills/**/SKILL.md` and `plugins/*/templates/*.md` for direct references to `plugins/(vdm|vdm-git)/(scripts|lib|hooks|templates|skills)/...`. Those paths only resolve inside this dev clone — at user time the plugin lives under `${CLAUDE_PLUGIN_ROOT}` (resolved by Claude Code). Use `${CLAUDE_PLUGIN_ROOT}/<subdir>/...` everywhere in user-time files. Bare plugin names (e.g. "the vdm plugin") are not flagged — only concrete subpaths.

A third check, added 2026-09-25: where a user-time file **invokes** a plugin file, the root is quoted — `"${CLAUDE_PLUGIN_ROOT}/scripts/x.sh" --flag`. The assistant copies such a command into a shell, and a plugin installed under a path with a space (`~/AI Projects/…`) splits there. An invocation is any occurrence in a fenced block, a line that opens with the root (an indented code block), or an inline span where the path takes an argument. A name in prose — `` Script: `${CLAUDE_PLUGIN_ROOT}/scripts/x.sh` `` — is not flagged: it is read or opened with a file tool, where a space does no harm and quotes would.

One carve-out, added 2026-09-04, and it sharpens the rule rather than excusing a case: the same substring **rooted at an install directory** (`~/.claude/plugins/…`, `~/.qwen/plugins/…`) is a user-time path by construction — it resolves on the user's machine and nowhere in this clone, the exact inverse of what the gate catches. It exists because `guard/SKILL.md` emits a git-hook snippet that runs in a plain shell, where `${CLAUDE_PLUGIN_ROOT}` is undefined (the harness sets it for skills, not for git hooks), so that snippet has to resolve the install path itself. The anchor must appear **before** the match on the same line; a bare dev-tree path on a line that merely mentions an install directory later is still a leak, and there is a red test for exactly that — otherwise the exemption would be a hole shaped like a sentence.

**gate red-tests.** `tests/gates.test.sh` is the fifth pre-commit gate, and it is a *meta*-gate: it breaks every invariant above **on purpose** and asserts the gate goes red and names the offending file — plus false-positive tests (a gate that over-fires gets switched off by its users, which is the same as not existing). It fires only when a gate script or the harness itself is staged, because it costs ~15s: **you cannot change a gate without re-proving it still goes red.**

Why it exists: the orphan audit shipped **blind**. `grep -rlF -- "$needle" --include=… .` puts `--` before the flags, which ends option parsing — so every `--include`/`--exclude` was handed to grep as a *filename*, not a filter. It accepted a `PROJECT_CHANGELOG.md` mention as a discovery hook (the one thing its own docs forbid) and passed every run for months, because every audited file happened to have a legitimate hook too. **It was green because it was blind, not because the tree was clean.** A gate does not exist until you have watched it fail — `exit 0` is also green. See `docs/llm/soft-guidance-vs-deterministic-gates.md` → "The orphan gate that never ran".

The harness materializes the **working tree** (not `git clone` of HEAD — pre-commit runs the scripts on disk, so a HEAD-based harness is blind to the regression you just wrote) and drops `tests/` from the copy (the harness names its own fixtures in plain text, and `.sh` counts as a source-code hook — left in place it would hook every fixture it creates and whitewash its own red tests). The observer must not sit inside the observed tree.

**crystal.** Backup to the `crystal-completion-guard` runtime hook (which catches the assistant flipping `status: done` mid-edit). The pre-commit variant catches IDE-direct edits that bypass the assistant — by the time it fires, the runtime hook already missed it, which is exactly when a deterministic check earns its keep. Reads the STAGED version of each workitem (`git show :path`) so the gate sees what's about to commit, not whatever sits on disk. Hardcoded to `docs/tasks/` (this repo doesn't override the default crystal root). The downstream-shipped equivalent — `vdm-git/scripts/crystal-precommit-check.sh` — checks every crystal root the suite resolves (`crystal.paths` or `crystal.path` in `.claude/vdm-plugins.json`, otherwise each `tasks/` directory in the repository).

**pii.** The repository is public, and its history keeps whatever was ever committed (crystal `public-repo-cleanup`). The gate runs `scripts/pii-scan.py` in two hooks: the pre-commit checks what the commit adds, lines and paths; `.githooks/commit-msg`, the only hook shown the message, checks the message and the author and committer. The exact layer reads the owner's address books and the intercom registry at run time, outside the repository, so no name is written here; morphology and NER catch the names the books do not know; patterns catch task keys, tracker mentions, addresses, hosts and phones. Every finding blocks, with its remedy. A word that names no one passes by a line in `scripts/pii-allow.txt`, and the gate reads the allowlist **staged** with the commit, so the line lands with the word. A disputed finding — a possible name neither the books nor the allowlist know — goes to Jev through the access layer — the agent whose intercom registry entry declares the role `access-layer`, called as `bin/<its identity> jev`: the candidate and at most 200 characters of its line, at most five per commit. The answer picks the remedy, a fictional name or the allowlist line, and never lets the commit through: what passes is what the allowlist names, so the next scan of the whole tree still finds nothing.

### Runtime hooks (ship with the plugin)

`plugins/vdm/hooks/hooks.json` wires the reminder hooks, the orphan-guard (fires after writes to `docs/llm/*.md`), and the crystal ones that implement the workitem discipline gate described above:

| Hook event | Script | What it does |
|------------|--------|--------------|
| SessionStart | `crystal-hydrate.sh` | Lists active in-progress workitems so the assistant Reads them before continuing; names those not in work with a promise past due (v2.72.0); in an ordinary or focused session with a live HQ session, only the list and the first steps (v2.73.0, v2.74.0); at most 9 000 characters, signals before the list, the rest by `--full` (v2.111.0); the first step of each active crystal (v2.112.0) |
| SessionStart | `intercom-identity-check.sh` | Registers this repo in the intercom agent directory and nags until its human names + description are present; otherwise prints who you are, pending mail, and any unclaimed inbox addressed to one of your names (v2.21.0). A store that cannot be reached — a link to a volume that is not up — is named so, not read as an empty one; every intercom command then exits 6 (v2.110.0) |
| UserPromptSubmit | `reminders.sh` → `docs-sync-reminder.sh`, `docs-distill-reminder.sh`, `learn-reminder.sh`, `changelog-reminder.sh`, `crystal-capture-reminder.sh`, `intercom-reminder.sh` | Per-prompt nudges (see Configuration section above), composed into **one** section by the dispatcher: silence if none speaks, a lone reminder unchanged, otherwise a header, the reminders that measured something this turn in order of consequence, and the standing habits (`changelog`, `learn`) folded into one line. Children run in parallel under a 25 s deadline, so a slow one costs only itself: each runs in a process group of its own, the deadline stops the whole group (subshells, python, `git grep`), and every child it stops leaves one line in `~/.claude/vdm/hook-timeouts/<machine>.log`. Silent inside a plugin cache directory. `docs-distill-reminder` is the synthesis drift signal — it delegates the actual scan to `distill-scan.sh` |
| PreToolUse (Write/Edit/MultiEdit) | `crystal-completion-guard.sh` | Blocks status:in-progress → status:done while `- [ ]` items remain |
| PreToolUse (Write/Edit/MultiEdit) | `crystal-lint.sh --pre-hook` | Blocks an edit that would leave a workitem off canon: the structure in full at every edit, Decision Log entries and `due:` dates only where the edit adds them, everything in a file that did not exist. Was the advisory PostToolUse check until v2.49.0 |
| PreToolUse (Bash/Monitor) | `kill-guard-hook.sh` → `kill-guard.py` | Refuses a signal to processes a pattern chose and nobody looked at: `pkill`/`killall` with an option after the pattern — BSD (macOS) reads it as another pattern, and on 2026-12-17 a trailing `-n` reached about 30 terminal tabs and three live agents — and `pkill -f` with its neighbours `kill $(pgrep -f …)` and `pgrep -f … \| xargs kill`. The refusal names the move: options first; `pgrep -fl` with the same arguments, then `kill <pid>` for the line checked. `pgrep` and `kill -0` pass; text (`echo`, heredoc, comment) is not a command; `sudo`, `timeout`, `bash -c`, `ssh` are read through. A command naming neither costs no interpreter — the floor of any bash hook (v2.100.0). procps `--full` reads as `-f`; after `pgrep -f`, any later `xargs … kill` of the same command counts as its pipe; a command whose quotes cannot be read is refused when it names pkill, killall, or pgrep beside kill (v2.100.1) |
| PostToolUse (Write/Edit/MultiEdit) | `orphan-guard-hook.sh` | Catches new `docs/llm/*.md` without a discovery hook |
| PostToolUse (Bash) | `crystal-lint.sh --bash-hook` | After a shell command that names a workitem: every uncommitted workitem that changed while a shell command of this session ran (`crystal-lint-bash-wrote.py`: ctime against the transcript, v2.109.0) is checked against HEAD — canon, a new sidetrack without a checkbox, `done` with open items. A command naming no workitem costs no process (v2.63.0) |
| PostToolUse (Write/Edit/MultiEdit) | `crystal-lint.sh --hook` | Catches an open sidetrack the change left without a `- [ ] … Sidetrack #N` line — only one the change introduced, measured against HEAD or, for a file HEAD does not have, against its text before the edit (v2.109.0); older ones stay with the done gate (v2.36.0). The canon check moved to PreToolUse in v2.49.0 |
| PostToolUse (Bash) | `shell-syntax-check.sh --bash-hook` | The same check for a shell file the command names that changed while it ran (`shell-syntax-bash-wrote.py`) — an edit through python or `sed -i`. A command naming no shell file reads no library; a path built from a variable is left to the pre-commit gate (v2.130.0) |
| PostToolUse (Write/Edit/MultiEdit) | `shell-syntax-check.sh --hook` | Catches a shell file that does not parse under the interpreter it will meet — the shebang's, and for bash also the PATH one — e.g. a bare `case` pattern inside `$( )`, which the stock macOS bash 3.2 rejects and bash 4+ accepts. Since v2.67.0 it also blocks a `$name` that sh or bash expands right against a non-ASCII character (`"«$t»"`): bash 3.2 under a UTF-8 locale reads that character's first byte as part of the name and substitutes nothing — write `${name}`. Opt out per project with `"shell-syntax": {"enabled": false}` (v2.36.0) |
| PostToolBatch, Stop, PreToolUse (Bash) | `intercom-midturn.sh` | A letter heard while the turn runs, by a session nobody sits at — one an agent started, or an intercom session: on its topic, an answer to its letter, a continuation of one it took. One line per letter with its `take`; at Stop the turn goes on; `vdx ai --close` is refused once per letter still untaken. With nothing new in the inbox it starts no process (v2.103.0). In every session: a letter it took that another machine took earlier or closed is named once — stop work on it (v2.104.0) |
| Stop | `crystal-stop-reminder.sh` | The user's end-of-turn status line: active workitems with open items (`systemMessage`, which the assistant never sees) |
| Stop | `crystal-grow-nudge.sh` | A plan-shaped answer (≥2 questions, or ≥5 numbered steps and a question) from a session that wrote into no workitem, with a tool or through Bash: one question per conversation to the assistant — new crystal or active one (v2.55.0; v2.62.0) |
| Stop | `reply-check-hook.sh` | The final reply names a task by its full key and elsewhere by the bare number: the places, to the assistant, which adds one line with the full keys (`additionalContext`; no second round). Code, links, years, sums, times, sizes, line numbers, `!512` and `#512` are silence. Keys come from the reply itself; the transcript is not read, and a reply without a key starts no process. Silent in a program's session (`claude -p`, SDK), where the last message is the result. Off with `reply-check.ticket-keys: false` (v2.118.0). Second check, `owner-asks`: a list of what waits for the user's word (Russian or English), its items short labels with no key, link or code, not explained in the reply: the assistant adds one line per item, what it does and its reference. Off with `reply-check.owner-asks: false` (v2.119.0). Third check, `waiting-question`: a question still waits for the user, and the end of the reply names it by its number, by an earlier message or by “above”, or leaves the text to be approved there or in a table of a file: the assistant adds the question in full as the last block, its first line starting with ❓. A question asked or told in the same reply, a quote, code, someone else's answer are silence; so is an intercom session. Off with `reply-check.waiting-question: false` (v2.128.0) |

Orphan-guard detail: without a discovery hook (CLAUDE.md ref / source-code @see / `docs/features/` ref / sibling `docs/llm/` ref) it exits 2 with a remediation message — a file git ignores is not audited (no clone has it) — surfacing as actionable feedback the assistant must address before the turn ends.

The audit script can also be invoked manually against any project that has `docs/llm/`:

```bash
bash plugins/vdm/scripts/check-doc-orphans.sh                 # audit all
bash plugins/vdm/scripts/check-doc-orphans.sh --file PATH     # one file
```

The same script is what `/vdm:docs-sync` Phase 1.5 calls — single source of truth.

## License

MIT

## Author

Dmitry Vorobyev — [vorobyev.org](https://vorobyev.org)
