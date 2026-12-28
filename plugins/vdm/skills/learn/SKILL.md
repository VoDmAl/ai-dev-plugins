---
name: learn
description: "PROACTIVELY capture knowledge. Auto-invoke when: (1) finding solutions after struggling with issues - the struggle itself is valuable to document, (2) discovering effective patterns worth preserving, (3) making mistakes that should never repeat, (4) establishing new project standards. The assistant SHOULD invoke this automatically after resolving complex problems WITHOUT waiting for user request."
license: MIT
---

# learn - Universal Knowledge Integration

## Purpose

Systematically capture and preserve knowledge for future LLM sessions — project knowledge in the project, lessons about the assistant's own conduct in the machine-wide cross-project layer (`~/.claude/vdm/rules.md`), and standing facts about the owner in the file beside it (`~/.claude/vdm/owner.md`). Automatically detects scenario type and routes through appropriate analysis before integrating knowledge across multiple storage locations.

**Integration with docs-sync**: This skill complements `/vdm:docs-sync` — while docs-sync focuses on `docs/features/` (user-facing), learn focuses on `docs/llm/` (technical/LLM-facing) and cross-cutting knowledge preservation.

## Usage

```bash
/vdm:learn "Knowledge to capture or situation to analyze"
/vdm:learn "Database migration failed and deleted tables"      # Problem → root cause
/vdm:learn "Found excellent caching pattern for API calls"     # Discovery → document
/vdm:learn "API errors should follow RFC 7807 format"          # Standard → systematic
```

## Configuration Sub-commands

`/vdm:learn [subcommand]` recognizes these as the first word of arguments. When no subcommand matches, behave as the regular learn skill described below.

| Subcommand | Effect on `.claude/vdm-plugins.json` → `learn` section |
|------------|--------------------------------------------------------|
| `off` / `disable` | Set `enabled = false` (hook stays silent) |
| `on` / `enable` | Set `enabled = true` |
| `proactive` | Set `mode = "proactive"` (fires every prompt — default) |
| `conditional` | Set `mode = "conditional"` (fires only when tree has changes) |
| `quiet` | Set `mode = "quiet"` (same as conditional today; tightened in fase 3) |
| `silent` | Set `mode = "silent"` (never fires) |
| `config` / `status` | Read and display the current section |
| `reset` | Remove the `learn` key (revert to defaults) |

**Defaults when the section is missing:** `enabled: true`, `mode: "proactive"`. Learn is intentionally proactive by default — knowledge capture moments are easy to miss.

### Config file path detection

1. `project_root` = `git rev-parse --show-toplevel` (fallback: `pwd`)
2. If `<project_root>/.claude/` exists → `<project_root>/.claude/vdm-plugins.json`
3. Else if `<project_root>/.qwen/` exists → `<project_root>/.qwen/vdm-plugins.json`
4. Else create `<project_root>/.claude/` and write to `<project_root>/.claude/vdm-plugins.json`

### Patching rules

1. Read the file (if missing, start with `{}`).
2. Modify only the `learn` key — preserve `changelog`, `docs-sync`, `git-guard` verbatim.
3. For `reset`, delete the `learn` key (do not leave `"learn": {}`).
4. Use the Edit/Write tool — **do not** invoke `jq`; users may not have it.
5. Final file must be valid JSON, 2-space indent, trailing newline.

## EXECUTION INSTRUCTIONS

The whole route runs in this session, with the tools every harness has. No
other skill and no named agent is called: the route used to hand a problem to
a framework's troubleshooting command and a document to its writer agent, and
where those were absent it had no step at all. A helper may draft a long
document where the harness has helpers; nothing below depends on one.

### For PROBLEM scenarios: establish the cause before writing anything

1. **Timeline.** What happened, in order. Each line comes from a source read
   now — a log, a diff, a transcript, a command's output — not from memory.
2. **Cause.** First name what the failed reply ran on:

       "${CLAUDE_PLUGIN_ROOT}/scripts/session-level.py"

   It prints the model and the effort level — of this session, or with
   `<session id> --at <time of the reply>` of the one where it happened — and,
   where the vdx profile asks for a level, that level. The reply ran below it:
   tell the user so before any rule is written, because the setting is a defect
   of its own. The level aggravates a failure and does not explain it: the same
   failures are found at the level asked for, so the search for the cause goes
   on. Not known is said as not known.

   Then ask «why» until the answer is a mechanism that can be changed: a
   check that was missing, a rule that allowed it, a field nobody fills. A
   person or a one-off is not a cause yet. Each «because» carries its evidence;
   one without evidence is a hypothesis, marked so and tested. Test hardest the
   hypothesis that explains the symptom at once.
3. **Verify.** Reproduce the failure, or show the control: the place where the
   signal appears with the cause and is gone without it.
4. **Fix at the mechanism**, beside the instance. The instance alone is a
   stopgap and is named as one. A check switched off or a test skipped is not
   a fix.
5. **Route** what was learned through the matrix below. The report to the user
   names the cause with its evidence, the model and effort of the failed reply,
   the fix, and what was not verified.

### For DISCOVERY scenarios:

Write the pattern into `docs/llm/` from `llm-template.md`: Purpose, When to
Use, Implementation with code examples, Gotchas ("Writing the document" below).

### For STANDARD scenarios:

Decide first whether the standard is safety-critical (→ CLAUDE.md, a brief
rule) or operational (→ `docs/llm/`), then write it there.

### For docs/llm/ file creation/updates:
```
Use Write or Edit tools targeting docs/llm/{topic}.md
```

## Automatic Scenario Detection

The skill analyzes input to determine the best processing route:

### Problem Indicators → Root-Cause Route

**Triggers**: error, failed, broken, disaster, problem, issue, bug, crashed, "went wrong", "didn't work", unexpected

**Process**:
1. Establish the cause in this session: timeline → cause → verification ("For PROBLEM scenarios" above)
2. Fix at the mechanism, beside the instance
3. Route findings to appropriate knowledge locations

**Example**:
```
/vdm:learn "Auth tokens keep expiring unexpectedly"
→ Detected: Problem scenario
→ Route: root-cause analysis, in this session
→ Output: cause with evidence → fix → knowledge integration
```

### Discovery Indicators → Documentation Route

**Triggers**: pattern, best practice, standard, approach, found, discovered, learned, observed, "working solution", "effective method"

**Process**:
1. Write for the reader who will use it: a future LLM session ("Writing the document" below)
2. Document pattern with context and examples
3. Update `docs/llm/` with structured documentation

**Example**:
```
/vdm:learn "Alpine.js x-effect works great for reactive dashboards"
→ Detected: Discovery scenario
→ Route: Technical documentation
→ Output: docs/llm/frontend-patterns.md update
```

### Standard Indicators → Systematic Documentation Route

**Triggers**: rule, convention, requirement, guideline, establish, define, "must always", "never do"

**Process**:
1. Analyze standard for scope and criticality
2. Determine appropriate storage locations
3. Create cross-references for discoverability

**Example**:
```
/vdm:learn "All API responses must include request-id header"
→ Detected: Standard scenario
→ Route: Systematic documentation
→ Output: CLAUDE.md rule + docs/llm/api-conventions.md
```

## Knowledge Routing Decision Matrix

**CRITICAL PRINCIPLE**: Keep CLAUDE.md lean — but not only for safety rules.

**First question, before any project address: is this lesson about the project,
or about the assistant?** Every address below is inside one project. A lesson
about how the assistant handles sources, evidence or the user, filed there, is
learned again in the next project — and the user ends up catching the same
failure once per project they work in.

### → Cross-project rules (`~/.claude/vdm/rules.md`)

One file for the whole machine, outside every repository. The vdm plugin loads
it into **every** session at start, whatever the project (hook
`shared-rules.sh`). Nothing to install, nothing to import.

**Criteria** (ALL apply):
- it is about the assistant's own conduct — how it treats a source, a claim, a
  piece of evidence, the user, a message — not about this project's subject,
  code or tools;
- it would be equally true in any project the user works in;
- the user said it applies everywhere ("в общее место", "везде", "в каждой
  области") **or** the same failure has now been caught in a second project.

One session cannot see a second project, and cannot see whether a rule already
in the layer still fails. `/vdm:retro` reads the owner's turns across every
session on the machine for both, and hands its proposals back here.

**Not here**: anything naming this project's files, people, tools or
conventions; a rule that only one project needs; safety rules for one
codebase. Those go to the project's CLAUDE.md or `docs/llm/`, as below.

**How to write it — fold the lesson into the layer, never append it.** A rule
is one heading and one paragraph: the hook delivers nothing else, and almost
nothing else is read (of 5 132 transcripts on this machine, 7 sessions opened
the file to apply a rule — 2026-10-19). So a lesson does not become a new rule
with a table and an origin line beside the others; a subagent folds it into
the whole layer, and may rewrite one rule or several so that the layer says it
once, generally (crystal `rules-dream`). The session's own context carries only
what comes back.

1. Take the file's fingerprint:

       "${CLAUDE_PLUGIN_ROOT}/scripts/rules-write.py" --hash

2. Dispatch a subagent with the prompt in
   `${CLAUDE_PLUGIN_ROOT}/skills/learn/fold-lesson.md`, and give it: the lesson
   (the user's words where there are any, the case in a sentence, and the model
   and effort it happened on — `session-level.py`, "For PROBLEM scenarios"), the
   fingerprint, the mode (`light` here), and a path for the candidate in the
   session's scratch directory — outside every repository. It writes the whole
   candidate file and returns what it changed and why.
3. Ask what changes for a session:

       "${CLAUDE_PLUGIN_ROOT}/scripts/rules-write.py" --diff <candidate>

   Exit 0 — headings and first paragraphs are as they were. Exit 1 — the layer
   changes. Either way read the diff yourself: every clause on a `-` line has
   to be found on a `+` line. A subagent's "nothing dropped" has hidden four
   cut meanings. Then install, with no question to the owner: their word is
   that a session works on its own within the gates, and the gates are step 4.

   One thing is theirs: a behaviour that goes away — a heading removed or
   renamed, or a clause that has no place in the new text. Put back what can
   be put back; for the rest ask one question that names what goes and what it
   was for, and hold the install until they answer.
4. Install — never by editing the file:

       "${CLAUDE_PLUGIN_ROOT}/scripts/rules-write.py" --base <fingerprint> <candidate> --session <session id>

   It refuses rather than lose someone else's lesson: exit 3 — the file
   changed since the fingerprint (another session or machine wrote it): start
   again from step 1; exit 4 — Syncthing has changes on the way, or a conflict
   copy lies beside the file: wait, or merge the copy, then start again; exit 5
   — the candidate does not fit the layer: the subagent folds tighter, and
   when it cannot without dropping a behaviour, the lesson waits in its memory
   record for the deep pass (step 6) — a full layer is that step's business,
   not a question to the owner; exit 6 — a heading would go: step 3, and their
   answer goes in as `--owner-word '<verbatim>'` — an exact run of what they
   typed in this session, looked up in its transcript. The version it replaces
   goes to `~/.claude/vdm/history/`.

   Then tell the owner, in the same answer: which rule now says what it did
   not say before, what it cost the neighbours, the level the failure happened
   on, and the line that puts the previous version back — the writer prints it.
5. The memory record the lesson came from, if any, becomes a pointer:
   `shared: rules.md → <rule heading>`. The level stays in the record, a line of
   its body — `Seen on: <model>, effort <level>.` — and not in the layer: a rule
   carries no origin.
6. **Near the budget, the deep pass.** When the installed layer carries 12 600
   bytes or more of the 14 000 (`shared-rules.sh --measure <file>`, beside
   `rules-write.py`, prints it), brief the agent that
   ships vdm: `/vdm:intercom send vdm rules-deep-pass-due`. There the same
   prompt runs in `deep` mode over the whole layer and the `conduct` records
   still waiting in every project; `/vdm:retro` hands its proposals there too.
   The pass is a procedure, not a question: it runs when it is due and installs
   by steps 3 and 4. It ends with the measure sent to every project that asked
   for it. A layer that cannot come down to the threshold with every behaviour
   kept goes to the owner with the sizes: what to drop, or a larger budget.

**The form of a rule**: the heading states the behaviour to follow; the
paragraph — two to four sentences — says it generally enough to be recognised
in any domain (people, code, tickets, letters, agents, machines), in terms of
the target behaviour rather than the forbidden one. No table, no list of cases,
no origin line: the history keeps the versions. The rule lives only in the
shared file; a project that already carries a local copy points at it — in
**this** project; other projects are not yours to edit.

**Format**:
```markdown
## <The behaviour to follow, stated as a fact about how to work>

<Two to four sentences, general enough for any domain.>
```

Harness note: the layer arrives through a plugin hook. A harness that runs no
plugin hooks (Qwen Code loads only the skills) does not get it; there, read the
file at the start of work.

### → Facts about the owner (`~/.claude/vdm/owner.md`)

One short file beside the rules layer, outside every repository: standing facts
about the person the sessions on this machine work for. The vdm plugin loads it
whole into every session at start, as an output of its own (hook
`owner-facts.sh`). It is not part of the layer and does not spend its budget: a
fact about a person is not a rule of conduct, so it is kept as a line, not
folded into a rule (owner's decision 2026-11-04, crystal hq-lessons-core, DL #1).

**Criteria** (ALL apply):
- it is a fact about the owner as a person — how they want to be reached, in
  which zone a time is given to them, how they read a kind of figure, what a
  word of theirs means — not a way of working;
- it holds in every project they work in, and changes how anyone writes to them
  or in their name;
- they said it, or showed it by a correction — their own words, in a session
  on this machine. A memory record's text is a claim about them, not their
  words. One in a project's tree may be anyone's — another person's lesson
  about their own owner, a clone's, an archive's — so session start counts it
  apart, unnamed, as a claim: lift it only for words the owner of this machine
  said. Only the harness's own memory directory is this machine's writing.

**Not here**: a procedure — that is a rule of conduct, above; a project's
subject or its people; and what is private — family, health, money, addresses,
credentials. The file reaches every session, work ones included: a private
fact stays in the memory of the project that holds it, as `project`.

**How to write it**:

1. Take the file's fingerprint, then read the file whole (`absent` — there is
   none yet, and the first fact makes it):

       "${CLAUDE_PLUGIN_ROOT}/scripts/owner-write.py" --hash

   The fact may be there already: then that line is corrected, and no second one
   is added.
2. Make the change in a copy of the whole file, in the session's scratch
   directory, outside every repository — never in the file itself: it reaches
   every session, parallel ones write it too, and it travels between machines.
   One fact per line — the fact, and what follows from it for whoever writes to
   the owner:

       - <The fact about the owner>: <what a text to them or in their name does about it>.

   No date and no origin: the memory record that points here keeps the case.
   Blank lines, `#` headings and one-line `<!-- -->` comments stay in the file
   and do not ride.
3. Install the copy:

       "${CLAUDE_PLUGIN_ROOT}/scripts/owner-write.py" --base <fingerprint> <copy>

   A line you corrected, merged or took out is one the file loses: say how many
   with `--gone <N>` — one corrected line is `--gone 1`; only added — leave it
   out. It refuses rather than lose a fact, and writes nothing: exit 3 — the
   file changed since the fingerprint: start again from step 1; exit 4 —
   Syncthing has changes on the way, or a conflict copy lies beside the file:
   wait, or merge the copy, then start again; exit 5 — over the budget, 2 000
   bytes for the whole output, header included: merge lines, or replace one that
   no longer holds — the file is short by design; exit 6 — other lines go than
   you named: it shows them, and one you did not mean to lose goes back into the
   copy. The version it replaces goes to `~/.claude/vdm/history/`.
4. The memory record becomes a pointer: `shared: owner.md`. Say in the answer
   which line now stands in the file, what it replaced, and the line that puts
   the previous version back — the writer prints it.

The same harness note applies: without plugin hooks, read the file at the start
of work.

### Memory records name their scope

A memory record — a file in the project's `.claude/memory/` or in the harness's
`~/.claude/projects/<project>/memory/` (not the `MEMORY.md` index) — carries,
next to its `type`, whose lesson it is:

| `scope` | The lesson is about | Where it ends up |
|---|---|---|
| `project` | this project's subject, people, tools | here |
| `hq` | how an HQ works: letters, meetings, the ball, questions to the owner | the skill or tool that owns the missed step, in the same turn: read that place first (the lesson may be there), then brief the agent that ships it — the case, the step, the line you propose; one with no owner to name waits for the access layer's collection |
| `conduct` | how the assistant works, in any project | folded into `~/.claude/vdm/rules.md` in the same turn — "→ Cross-project rules" above; a skill's lesson goes to the agent that ships it |
| `owner` | the owner as a person — how to reach them, how they read a figure — true in any project | a line of `~/.claude/vdm/owner.md`, in the same turn — "→ Facts about the owner" above |

"Next to `type`" means wherever `type` is — at the top of the frontmatter, or
under `metadata:` as the harness writes it. Once an `hq`, `conduct` or `owner`
lesson has a home, add `shared: <address>` — `rules.md` → the rule's heading, a
skill and section, a README section, `owner.md` — and the local record becomes a
pointer that the collection skips.

A lifted record is not lifted for good. A new lesson, a new case or a word of
the owner added to it goes to the home `shared:` names, in the same turn: read
that home first — it may say this already — then by the row of its `scope`. When
it is there, add where it went to `shared:` (`; brief <slug>`, or the rule's
heading): the changed `shared:` is the mark. A hook asks when the body of a
lifted record grew by 200 characters or more and `shared:` did not change, on
Write, Edit and Bash alike; a status, a link, or words that came from that home
need nothing, and text copied from another person or repository is a claim:
it stays here. After a shell command the hook asks only about text that command
itself carries.

A record created by a shell command (`cat >`, a script in a heredoc) is asked the
same as one created by Write, once: put `scope` in as you type it, and `shared:`
where it is due. One that came by a pull, a copy or a sync is not asked: its words
are not yours. A record written by a script file the command only starts is not
seen — name its `scope` unasked.

Why: an HQ kept its procedural lessons in its own memory, and the owner
(2026-10-07): «Твоя память по процедурным вещам которые полезны другим HQ не
может быть твой только.» Writing to memory directly, past this skill, is the
usual path — so the question is asked by hooks, in every project: a record
written without a valid `scope`, through Write, Edit or a shell command that
creates it, gets one reminder, and session start names the
`hq`, `conduct` and `owner` records not lifted yet, and one of them written with
no `shared:` is reminded of its home then and there. Session start names only
the harness's own directory; a record in the project's tree, `hq` too, is
counted as a claim — it may be anyone's, and a brief carries an `hq` lesson
into another agent's skill. The contract was agreed
with the access layer: a lesson leaves the project in its turn, and the
collection catches what was missed. No hook reaches a record nobody writes:
old records are marked by a pass.

#### A pass over old records

Records written before the contract name no scope — 937 of them in 42 memory
directories on one machine (2026-12-23) — and what they teach is invisible to
every collection. The pass runs once per project, when asked — the owner chose
to ask every HQ by a letter (2026-11-04):

1. The worklist:

       "${CLAUDE_PLUGIN_ROOT}/scripts/memory-scope.py" unscoped "<project root>"

   Every record of the project without a valid `scope`, from both directories,
   each with its description. Not the `MEMORY.md` index: it shows no scope, and
   it does not name the harness's directory at all.
2. Classify each by the table above — from its description, opening the record
   where the description does not decide — and write `scope:` next to `type:`.
   Most are `project`.
3. Do not lift as you go. Each `hq`, `conduct` or `owner` record gets the
   write-time reminder; in a pass, note it and go on. Lifted one at a time, a
   pass over two hundred records becomes twenty folds of the layer.
4. At the end, lift what was found, one batch per home: the `owner` facts as
   lines of the owner's file; the `conduct` lessons in one fold, all of them
   given to the subagent together; the `hq` lessons in one brief per agent
   that ships an owning skill. The ones with no owner to name wait for the
   access layer's collection.
5. The pass is over when the worklist exits 0. It then says how many lessons
   are still waiting to be lifted — zero, when step 4 is done.

### → CLAUDE.md Rules

**Criteria** (ANY applies):
- Safety violations that can cause data loss or unauthorized actions
- Historical disasters that must never repeat
- Absolute prohibitions: "NEVER do X under any circumstances"
- **Concise behavioral rules** when `docs/llm/` doesn't exist and creating it would be overkill for a single rule

**Limit**: Maximum 2-3 new rules per learn execution

**Format**:
```markdown
## Critical Rules
N. **Rule title** — Brief explanation (historical context if applicable)
```

### → Transient knowledge

Knowledge that goes stale by itself goes to `docs/llm/` like the rest, under a
`⚠️ Transient` marker with the date it was observed and what will make it
obsolete. The next reader then knows to check it before relying on it.

**Transient**:
- Current environment configuration (may change with infrastructure updates)
- Session workflows (processes that evolve over time)
- Temporary workarounds (until proper fix is implemented)

**Not transient** — plain `docs/llm/`, no marker:
- Version conflicts (e.g., PHPUnit 9.6 vs 10.5)
- API constraints that won't change
- Tool incompatibilities

**Key question**: "Will this knowledge become stale if I don't update it?"
- YES → `docs/llm/` with the transient marker
- NO → `docs/llm/` + CLAUDE.md Quick Access (permanent)

### → docs/llm/ Technical Documentation

**Best for**:
- Technical patterns with code examples
- Framework-specific best practices
- Detailed multi-step procedures
- Integration guidelines and anti-patterns
- Architecture decisions and rationale

**Format**: Use `templates/llm-template.md` structure

### → docs/llm/ Bootstrap

**If `docs/llm/` doesn't exist**: Create it. Don't silently fall back to memory or auto-memory.

```
docs/llm/ exists?
├─ YES → Write/update file there
└─ NO
   ├─ Knowledge is substantial (pattern, procedure, multiple rules)?
   │  └─ Create docs/llm/ directory + file from template
   ├─ Knowledge is a single concise rule?
   │  └─ CLAUDE.md is acceptable (even if not safety-critical)
   └─ NEVER fall back to auto-memory just because docs/llm/ is missing
```

### Routing Decision Tree

```
Is this about the ASSISTANT'S OWN CONDUCT, true in any project (see criteria)?
├─ YES → ~/.claude/vdm/rules.md (cross-project layer) — and nothing in this project
└─ NO ↓

Is this a STANDING FACT ABOUT THE OWNER as a person, true in any project and not
private (see criteria)?
├─ YES → a line of ~/.claude/vdm/owner.md, by owner-write.py — and the memory record, if any, points
│        there: `scope: owner`, `shared: owner.md`
└─ NO ↓

Is this about HOW AN HQ WORKS — letters, meetings, the ball, the sheet, questions
to the owner — and useful to every HQ, not about this project's people or tools?
├─ YES → a memory record here with `scope: hq` (see "Memory records name their
│        scope"); the access layer collects these from every project and the
│        owner picks the home. Once lifted: `shared: <address>`.
└─ NO ↓

Is this a SAFETY-CRITICAL rule that prevents disasters?
├─ YES → CLAUDE.md (brief rule) + docs/llm/ (details, create dir if needed)
└─ NO
   ├─ Is this a CONCISE behavioral rule (1-2 lines)?
   │  └─ YES → CLAUDE.md (acceptable even if not safety-critical)
   ├─ Is this PERMANENT technical knowledge (patterns, constraints, quirks)?
   │  └─ YES → docs/llm/ (create dir if needed) + CLAUDE.md Quick Access
   ├─ Is this TRANSIENT operational procedure (current env, workflow that may change)?
   │  └─ YES → docs/llm/ under a `⚠️ Transient` marker, with the date observed
   └─ Is this TECHNICAL pattern knowledge (patterns, architecture)?
      └─ YES → docs/llm/ (create dir if needed)
```

**Key distinction**:
- **PERMANENT** = Version conflicts, API constraints, tool incompatibilities → docs/llm/ (won't change without code change)
- **TRANSIENT** = Environment variables, current workflow steps, session context → docs/llm/ under the transient marker (may need updates)
- **NEVER** use auto-memory as a fallback for project knowledge — it's for the assistant's own operational state, not project docs

## Writing the document

When documenting discoveries and patterns, apply these principles:

**Audience Focus**: Write for future LLM sessions, not humans. Include context that helps LLM understand when/how to apply knowledge.

**Clear Structure**: Use consistent headings: Purpose → When to Use → Implementation → Examples → Gotchas

**Working Examples**: Always include code samples that can be directly used or adapted.

**Anti-Patterns**: Document what NOT to do alongside correct approaches.

## Integration with docs-sync

| Aspect | docs-sync | learn |
|--------|-----------|-------|
| Focus | `docs/features/` (user-facing) | `docs/llm/` (technical) |
| Trigger | Code changes | Knowledge capture |
| Output | Product documentation | Technical patterns |
| Audience | Users, stakeholders | LLMs, developers |

**Complementary Usage**:
```bash
# After implementing a feature
/vdm:docs-sync              # Update user-facing docs
/vdm:learn "Pattern used"   # Capture technical knowledge
```

## Execution Protocol

### Phase 1: Scenario Detection

Analyze user input for keywords:

```
🔍 Analyzing input for scenario type...

PROBLEM keywords: error, failed, broken, disaster, problem, issue, bug, crashed, "went wrong", "didn't work", unexpected
DISCOVERY keywords: pattern, best practice, approach, found, discovered, learned, observed, "working solution"
STANDARD keywords: rule, convention, requirement, guideline, establish, define, "must always", "never do"

📋 Detected: {Problem|Discovery|Standard}
   Indicators: {matched keywords}
   Route: {root cause | documentation | standard}
```

### Phase 1.5: Interactive Clarification

**Skip with `--no-ask`** when the user's formulation is already precise and unambiguous.

**Purpose**: Before routing, clarify WHAT exactly to capture. Analyze conversation context — recent actions, files touched, errors encountered — and propose concrete knowledge formulations.

**Process**:
1. **Context scan** — review recent conversation: what was done, which files were modified, what errors occurred, what solutions were found
2. **Extract candidates** — formulate 2-4 specific, actionable knowledge statements derived from context
3. **Present via AskUserQuestion** — let user select, combine, or rewrite

**Auto-skip conditions** (behave as `--no-ask`):
- User provided an explicit, complete formulation (e.g., `/vdm:learn "Always use composer test:unit:phpunit"`)
- Input is a single clear rule or fact with no ambiguity
- Flag `--no-ask` is present

**When to clarify** (default):
- Proactive invocation after problem resolution (context is rich, need to pick what matters)
- Vague input: "remember this", "save what we learned", "that pattern"
- Multiple potential insights exist in recent context

```
🔍 Analyzing conversation context for knowledge candidates...

📋 Proposed knowledge to capture:
   1. "{concrete formulation extracted from context}"
   2. "{another formulation}"
   3. "{yet another formulation}"

→ AskUserQuestion:
   question: "What knowledge should we capture from this session?"
   header: "Knowledge"
   multiSelect: true
   options:
     - label: "{formulation 1}"
       description: "{brief context why this matters}"
     - label: "{formulation 2}"
       description: "{brief context}"
     - label: "{formulation 3}"
       description: "{brief context}"
   # User can select multiple, edit via "Other", or add their own
```

**After user responds**:
- Selected items become the input for Phase 2 (each item may route independently)
- User's "Other" text replaces/supplements proposed formulations
- Multiple selections may produce multiple knowledge entries across different locations

### Phase 2: Execute Route

**IF Problem detected:**
```
→ Timeline from sources read now → cause, each «because» with its evidence → verification
→ Fix at the mechanism, beside the instance
→ Extract: root cause, resolution, prevention measures
```

**IF Discovery detected:**
```
→ Draft the pattern for docs/llm/ in the llm-template structure
```

**IF Standard detected:**
```
→ Determine the criticality level: safety-critical (CLAUDE.md) or operational (docs/llm/)
→ Draft the standard for that location
```

### Phase 3: Knowledge Routing

Based on analysis results, determine storage locations:

```
📍 Knowledge routing decision:
   CLAUDE.md: {Yes/No — only if safety-critical, max 2-3 rules}
   docs/llm/: {Yes/No — if technical pattern/details}
   Transient marker: {Yes/No — if it will go stale by itself}
```

### Phase 4: Integration — ACTUAL TOOL CALLS

**For CLAUDE.md updates:**
```
→ Read(file_path="CLAUDE.md")
→ Edit(file_path="CLAUDE.md", old_string="...", new_string="...with new rule...")
```

**For docs/llm/:**
```
→ Check if a file on the topic exists: list docs/llm/ for {topic}*.md
→ If exists: Edit(file_path="docs/llm/{topic}.md", ...)
→ If not: Write(file_path="docs/llm/{topic}.md", content="...from template...")
```

#### Discovery Hook Gate — ENFORCED after creating a NEW docs/llm/ file

A `docs/llm/{topic}.md` without a back-reference is orphan: it lives on disk but is invisible at runtime, because only `CLAUDE.md` is auto-loaded into every LLM session. Existence on disk ≠ availability in context.

**Enforcement is automated.** A `PostToolUse` hook (`${CLAUDE_PLUGIN_ROOT}/scripts/orphan-guard-hook.sh`) runs `check-doc-orphans.sh --file {path}` after every `Write`/`Edit`/`MultiEdit` to a markdown file; the audit itself decides what is in scope — `docs/llm/*.md` **and** synthesis documents (any `.md` declaring `covers:`, the `/vdm:docs-distill` tier), of either only what git does not ignore. If the file has no hook, the harness blocks with exit 2 and surfaces the remediation on stderr — so the assistant cannot silently leave an orphan behind in Claude Code. In harnesses without `PostToolUse` support, this section is the manual fallback contract.

**Treat the discovery hook as a hard step of Phase 4, not a recommendation.** Phase 4 is not complete without it.

After every `Write(docs/llm/{topic}.md)` for a brand-new file, you MUST add at least ONE of:

**(a) CLAUDE.md back-reference** — preferred for cross-cutting rules, anti-patterns, and behavioral guidance:
```
→ Read(file_path="CLAUDE.md")
→ Edit(file_path="CLAUDE.md", add a brief NEVER/ALWAYS rule that links to docs/llm/{topic}.md)
```

**(b) Source-code comment** — for module-local technical details (e.g. patterns specific to one script/service):
```
→ Edit(file_path="path/to/relevant/module.{ext}", insert a language-appropriate comment near the code the doc explains:
        # See docs/llm/{topic}.md     (shell / python)
        // @see docs/llm/{topic}.md    (js / ts / go / php / java / rust)
        <!-- @see docs/llm/{topic}.md --> (html / xml)
)
```

**Both (a) and (b)** are also fine, and often the right answer when the doc covers both a high-level rule and a specific module.

**Decision aid** — if it's unclear which hook fits, ask the user via `AskUserQuestion`:
```
question: "How should docs/llm/{topic}.md be discoverable in future sessions?"
header:   "Discovery hook"
options:
  - label: "CLAUDE.md rule + link"
    description: "Best for cross-cutting rules / NEVER-DO patterns the assistant must always know"
  - label: "Source-code comment"
    description: "Best for module-local detail; specify which file"
  - label: "Both"
    description: "Cross-cutting rule with a specific anchor in code"
```

**Editing an existing `docs/llm/` file** is exempt — the hook already exists (or its absence will be caught by `/vdm:docs-sync` Phase 1.5 orphan audit).

**Anti-pattern** to avoid: writing a new `docs/llm/{topic}.md`, declaring "the rule is already covered by an abstract clause in CLAUDE.md" and skipping the back-reference. Abstract rule ≠ concrete page; without the explicit link the page is unreachable.

### Phase 5: Verification

```
✅ Knowledge integrated:
   - CLAUDE.md: {rule added, if any}
   - docs/llm/: {file updated/created, if any}

🔗 Cross-references verified
```

## Examples

### Example 1: Problem → Multi-Location Knowledge

**Input**: `/vdm:learn "Unauthorized git commits happened, broke production"`

**Detection**: Problem (keywords: "unauthorized", "broke")

**Output**:
```markdown
# CLAUDE.md (NEW RULE)
N. **ALWAYS ask before git commits** — Prevents unauthorized commits to production

# docs/llm/git-safety.md
## Git Commit Safety Protocol
[Root cause with its evidence, the pre-commit checklist, recovery procedures]
```

### Example 2: Discovery → Pattern Documentation

**Input**: `/vdm:learn "Found that Alpine.js x-data with $watch handles form state elegantly"`

**Detection**: Discovery (keywords: "found", "elegantly")

**Output**:
```markdown
# docs/llm/alpine-patterns.md (UPDATED)
## Form State Management with x-data and $watch

### When to Use
- Complex forms with interdependent fields
- Real-time validation requirements

### Implementation
[Code example with explanation]

### Gotchas
- Watch callbacks run on initial mount
- Deep watching requires specific syntax
```

### Example 3: Standard → Systematic Documentation

**Input**: `/vdm:learn "All database migrations must be reviewed before execution"`

**Detection**: Standard (keywords: "must be", implies requirement)

**Output**:
```markdown
# CLAUDE.md (if safety-critical)
N. **Review all migrations before execution** — Prevents data loss from auto-generated SQL

# docs/llm/database-migrations.md
[Full migration safety protocol with examples: 1. Generate migration 2. Review SQL for DROP/DELETE 3. Test on dev 4. Execute]
```

### Example 4: Permanent vs Transient Knowledge

**Input**: `/vdm:learn "Use composer test:unit:phpunit, not bin/phpunit — version conflict"`

**Detection**: Discovery (keyword: "use"), but requires PERMANENCE analysis

**Analysis**:
- Is this transient? NO — PHPUnit version conflict (9.6 vs 10.5) is baked into project structure
- Will it become stale? NO — won't change unless composer.json or Symfony Bridge changes
- Conclusion: PERMANENT technical knowledge

**Output**:
```markdown
# docs/llm/testing-standards.md (PERMANENT)
⚠️ PHPUnit Version Conflict Warning
- bin/phpunit uses Symfony Bridge with PHPUnit 9.6
- composer.json requires PHPUnit 10.5
- ALWAYS use: composer test:unit:phpunit

# CLAUDE.md Quick Access (PERMANENT reference)
- **PHPUnit Tests**: `composer test:unit:phpunit` (NEVER use bin/phpunit — version conflict!)

# ❌ No transient marker — this is permanent
```

**Contrast with transient knowledge**:
```
/vdm:learn "Current dev server uses port 8080 instead of 8000"
→ This IS transient (may change with next docker-compose update)
→ Route to docs/llm/ under a `⚠️ Transient` marker, with the date observed
```

## Manual Override Flags

When automatic detection needs adjustment:

```bash
/vdm:learn "topic" --force-problem      # Force root-cause route
/vdm:learn "topic" --force-discovery    # Force direct documentation
/vdm:learn "topic" --force-standard     # Force systematic establishment
```

Clarification control:
```bash
/vdm:learn "topic" --no-ask            # Skip interactive clarification, use input as-is
```

Routing control:
```bash
/vdm:learn "topic" --critical-only      # Only CLAUDE.md update
/vdm:learn "topic" --docs-focus         # Prioritize docs/llm/
```

## Quality Gates

**Knowledge integration is NOT complete until:**

- [ ] Interactive clarification passed (or skipped via --no-ask / auto-skip)
- [ ] Scenario correctly detected and routed
- [ ] Analysis completed — for a problem, the cause is shown with its evidence and verified
- [ ] Knowledge routed to correct location(s)
- [ ] CLAUDE.md updated ONLY if truly critical (max 2-3 rules)
- [ ] docs/llm/ follows template structure
- [ ] Cross-references enable future discoverability
- [ ] No knowledge orphaned or made inaccessible
- [ ] **Every newly-created `docs/llm/*.md` has at least one discovery hook** (CLAUDE.md back-ref OR source-code comment) — see Phase 4 "Discovery Hook Gate"

## Templates

Use templates from this plugin for consistent documentation:

- `templates/llm-template.md` — For `docs/llm/{topic}.md` files

When creating new `docs/llm/` files, copy the template and fill in:
- Purpose (why this knowledge exists)
- Current Implementation (how it works)
- Code Patterns (with examples)
- Gotchas/Warnings (what to avoid)
