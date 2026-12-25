---
name: docs-sync
description: "INVOKE BEFORE COMPLETING any task that changes user-facing behavior. Required step in Definition of Done: sync documentation with code changes. Never declare task complete without documentation update."
license: MIT
---

# docs-sync - Automatic Documentation Synchronization

## Purpose

Ensures project documentation always reflects the current state of product capabilities. Documentation is treated as part of Definition of Done — code changes are not complete without corresponding documentation updates.

Adapts to any project documentation structure — not limited to `docs/features/`.

## Configuration Sub-commands

`/vdm:docs-sync [subcommand]` recognizes these as the first word of arguments. When no subcommand matches, behave as the regular docs-sync skill described below.

| Subcommand | Effect on `.claude/vdm-plugins.json` → `docs-sync` section |
|------------|------------------------------------------------------------|
| `off` / `disable` | Set `enabled = false` (hook stays silent) |
| `on` / `enable` | Set `enabled = true` |
| `proactive` | Set `mode = "proactive"` (looks on every prompt, no throttle — still silent without a pair) |
| `conditional` | Set `mode = "conditional"` (fires only when tree has changes) |
| `quiet` | Set `mode = "quiet"` (same as conditional today; tightened in fase 3) |
| `silent` | Set `mode = "silent"` (never fires) |
| `config` / `status` | Read and display the current section |
| `reset` | Remove the `docs-sync` key (revert to defaults) |

**Defaults when the section is missing:** `enabled: true`, `mode: "smart"` (looks while the tree is dirty, at most once per 10 minutes or 5 prompts).

### Config file path detection

1. `project_root` = `git rev-parse --show-toplevel` (fallback: `pwd`)
2. If `<project_root>/.claude/` exists → `<project_root>/.claude/vdm-plugins.json`
3. Else if `<project_root>/.qwen/` exists → `<project_root>/.qwen/vdm-plugins.json`
4. Else create `<project_root>/.claude/` and write to `<project_root>/.claude/vdm-plugins.json`

### Patching rules

1. Read the file (if missing, start with `{}`).
2. Modify only the `docs-sync` key — preserve `learn`, `changelog`, `git-guard` verbatim.
3. For `reset`, delete the `docs-sync` key (do not leave `"docs-sync": {}`).
4. Use the Edit/Write tool — **do not** invoke `jq`; users may not have it.
5. Final file must be valid JSON, 2-space indent, trailing newline.

## Automatic Activation

**Via Hook (vdm 2.46.0+):** A `UserPromptSubmit` hook names **pairs** and is silent without one. A pair
is a document outside the uncommitted change that names an identifier the change's code **removed or
rewrote**, or that the changed code points at with `@see`. Identifiers are `--flags`, `snake_case`,
`kebab-case`, `dotted.names`, `camelCase`, `ENV_VARS` from the old side of the diff, outside comments
and test files (their lines are fixture data); a
name that more than a fifth of the documents use (the project's own name) links nothing. A `--flag`
counts only where the document gives it to the changed command: the name of the changed file, without
its extension, stands on that line or the one beside it, or in the document's path (vdm 2.112.2) —
`--json` alone belongs to every command. Crystals,
their `references/` and changelogs are records, never candidates. Names come from code, not data
(vdm 2.93.0): a `.jsonl`, `.ndjson`, `.csv`, `.tsv`, `.txt` or `.log` file gives none, nor does a
file that gave more than 30 in one change — on a project of notes they were ticket keys and slugs,
and the search ran for minutes. The search has a 10 s deadline; past it the hook is silent.

**At the commit (vdm-git 2.19.0+):** `git-guard-prepare` prints the same pairs for the paths it
prepares. That is where "before completing" becomes an act: a document fixed now goes into the same
commit (`git add` it, prepare again with `--supersede`).

Both run `"${CLAUDE_PLUGIN_ROOT}/lib/docs-pairs.py"`. Why the hook was rebuilt: its list came from the
path components of every dirty file, the project's name was one of them, and in one project 94
reminders in 11 days showed the same first ten documents — the stale one third every time — while the
skill ran once.

**What the pairs cannot see** is a document that contradicts itself. In that field case the stale
document was edited in the very commit that made it stale: a paragraph was appended, and the heading
and the rule in its introduction still said the opposite. That is this skill's job (Step 6 below).

**Via Skill:** Invoke `/vdm:docs-sync` explicitly for full deep discovery with relevance scoring.

This skill activates when:
- Working on code that affects user-facing product behavior
- Adding, modifying, or removing product features
- Changing commands, UI, API endpoints, or user workflows

## Deep Discovery Protocol (Manual Invocation)

When invoked via `/vdm:docs-sync`, perform the full discovery pipeline:

### Phase 0: Open crystals sweep

Before discovery, check for active crystal workitems in the repo. They
surface unresolved obligations the user may want to address during this
docs-sync pass — separately from the documentation discovery itself.

```bash
Bash(command='bash "${CLAUDE_PLUGIN_ROOT}/scripts/list-open-crystals.sh"', ...)
```

Exit 0 always. Empty stdout → no active crystals and no drift, skip this
section. Non-empty stdout → prepend to the Phase 3 report verbatim — the
script formats the output (DL #13 in crystal-multi-root):

**Single-root** (1 resolved root):
```
→ Open crystals: <slug-1> (N open), <slug-2> (M open)
```

**Multi-root** (≥2 resolved roots — monorepo / vault):
```
→ Open crystals:
  - <root-1>: <slug-a> (N), <slug-b> (M)
  - <root-2>: <slug-c> (K)
```

**Audit line** (appended when any workitem has non-canonical `status:`):
```
⚠ Non-canonical statuses: N workitems. /vdm:crystal-cave to triage.
```

Visibility-only. Does not block, gate, or modify the docs-sync flow — the
crystal-cut gate is a separate skill, this is just a heads-up.

### Phase 1: Discovery

**Step 1 — Change detection:**
- `git diff --name-only HEAD` → list of changed files
- If clean: use conversation context to identify affected files/areas

**Step 2 — Documentation map:**
- Glob `**/*.md` across the project (exclude `.git/`, `node_modules/`, `vendor/`)
- Categorize found docs: README, CLAUDE.md, feature docs, API docs, guides, changelogs, etc.
- Note the project's documentation structure (flat, nested, by-feature, by-type)

**Step 3 — Direct references:**
- Grep changed files for `@see` annotations pointing to `.md` files
- Grep changed files for markdown links (`[text](path.md)`)
- These are highest-priority matches

**Step 4 — Keyword extraction:**
- Start from the pairs: `python3 "${CLAUDE_PLUGIN_ROOT}/lib/docs-pairs.py" --worktree --max-docs 20`
  (`--staged` for what is staged, `--commit <rev>` for a commit already made)
- Then extend by reading: function names, class names, config keys, endpoint paths, service names, env
  variables the pairs missed — a behavior described in plain words has no identifier to match
- Focus on specific terms (e.g., `STRIPE_API_KEY`, `UserService`, `/api/webhooks`) over generic ones

**Step 5 — Cross-reference chains:**
- Check found docs for links to other docs → follow one level deep
- If doc A references doc B, and A is affected, B may need review too

**Step 6 — Documents in the change itself:**
- For every document the change edits, re-read its title, the heading of each edited section and its
  introductory rules against the new lines. A document that grew by a paragraph while its heading
  still says the opposite is stale, and no pair will name it: it is part of the change

### Phase 1.5: Orphan Audit (docs/llm/ + synthesis documents)

Independent of which files changed: audit the long-lived docs for **discovery-hook drift**. Two families, one rule:

1. every `docs/llm/*.md`;
2. every **synthesis document** — any `.md` declaring `covers:` in frontmatter (the `/vdm:docs-distill` tier), wherever the project put it.

Of either family, only what the repository carries: a file git ignores — a local-only draft a project allows in `docs/llm/` — is out. No clone has it, and a hook from a tracked file would point at nothing. A tracked file stays in even when an ignore pattern matches it.

Skip if neither exists.

**Why this matters.** Only `CLAUDE.md` is auto-loaded into every session. Every other doc has to be grep'd into context from some entry point. A doc with **no back-reference anywhere** is functionally invisible at runtime — it lives on disk and cannot be reached, i.e. it is *current and unreachable*, which is worse than being stale. Treat the discovery hook as a mandatory artifact of every such file, not an optional nicety.

Synthesis docs belong here for a reason that is easy to miss: **the drift signal does not save them.** A synthesis whose covered inputs happen not to change never drifts, so it is never named by the reminder — an unreferenced one would stay silent forever.

**Source of truth — the audit is a script, not a checklist.** The skill must shell out to it rather than re-derive the algorithm:

```bash
Bash(command='bash "${CLAUDE_PLUGIN_ROOT}/scripts/check-doc-orphans.sh"', ...)
```

Exit codes:
- `0` — clean, no orphans (or nothing to audit)
- `1` — at least one orphan; stderr lists each file with remediation options
- `2` — usage error

The script categorizes hooks into: `CLAUDE.md` ref, source-code ref (broad set of source extensions), `docs/features/` ref, sibling `docs/llm/` ref, and **a reference from a synthesis document** (arriving at the whole is exactly how a reader finds the parts). It explicitly **discounts** `PROJECT_CHANGELOG.md` matches — changelog entries describe history, not a discovery path.

**Wiring into Phase 3 output.** When the script reports orphans (exit 1), surface them as a dedicated section in the deep-discovery report:

```
🚨 docs/llm/ orphans (no discovery hooks — invisible to future LLM sessions):
  - docs/llm/{name}.md
    Pick one:
      (a) Add a brief rule + link in CLAUDE.md (preferred for cross-cutting rules / anti-patterns)
      (b) Add `# See docs/llm/{name}.md` (or language-appropriate comment) in the relevant module/script
      (c) Retire — delete the file if the knowledge is stale
```

The same script is also wired as a `PostToolUse` hook (`${CLAUDE_PLUGIN_ROOT}/scripts/orphan-guard-hook.sh`) that fires automatically after Write/Edit/MultiEdit on a `docs/llm/*.md` file — so creation-time drift is caught even outside `/vdm:docs-sync` invocations. Phase 1.5 here is the audit-mode counterpart for files that already exist.

### Phase 2: Relevance Scoring

Rank discovered documents by relevance:

| Priority | Criteria | Example |
|----------|----------|---------|
| 🔴 HIGH | Direct `@see` reference from changed file | `@see docs/stripe-setup.md` in changed code |
| 🔴 HIGH | Doc mentions changed function/class/endpoint by name | `docs/api.md` mentions `createWebhook()` |
| 🟡 MEDIUM | Thematic match (same domain/feature area) | Stripe docs + Stripe code changes |
| 🟡 MEDIUM | Cross-reference from a HIGH-priority doc | Doc linked from an affected doc |
| 🟢 LOW | General project docs (README, CLAUDE.md) | Check if they reference affected areas |
| ⚪ SKIP | No connection to current changes | Unrelated feature docs |

**Filter aggressively**: better to miss a non-obvious doc than to flood with false positives.

### Phase 3: Concrete Output

Present results as an actionable checklist:

```
📋 Documentation sync — deep analysis results:

🔴 Must update:
  - docs/stripe-setup.md — contains Stripe env vars setup, you added STRIPE_WEBHOOK_SECRET
  - .env.example — missing new STRIPE_WEBHOOK_SECRET variable

🟡 Review and update if needed:
  - CLAUDE.md — Environment Variables section, may need new var reference
  - docs/api.md — Webhooks section describes old flow, verify still accurate

🟢 Probably fine, quick check:
  - README.md — mentions Stripe integration in overview, verify still accurate

🚨 docs/llm/ orphans (Phase 1.5 audit):
  - docs/llm/feature-flags.md — no back-reference outside the file itself
    Pick one: (a) CLAUDE.md rule  (b) source-code comment  (c) retire

Changes to sync:
  - [specific section] in [specific file]: [what needs to change]
```

**Key principle**: not "update docs" but "in file X, section Y doesn't reflect change Z".

## Behavioral Protocol

### Feature Detection (Start of Work)

At the beginning of any task, identify the related documentation and announce:

```
📋 Feature: {feature_name} → {doc_path}
   Key files: {list of main implementation files}
```

**How to detect the feature:**
1. Check for `@see` annotations in touched files → direct doc links
2. Look at directory structure (e.g., `Service/Evernote/` → Evernote feature)
3. Analyze the task context and affected functionality
4. If unclear, ask the user to confirm

### Change Tracking (During Work)

While working, mentally track:
- What product capabilities are changing (added/modified/removed)
- What user-facing behavior is affected
- Which documentation sections will need updates

### Documentation Sync (Before Completion)

**CRITICAL**: Never declare a task "complete" or "done" without addressing documentation.

**For product changes** (affects user-facing behavior):
1. Update relevant documentation to reflect current state
2. Add changelog entry with date and brief description
3. Verify bidirectional links (code ↔ docs)

**For refactoring only** (tests confirm no behavior change):
1. Add brief changelog entry: `YYYY-MM-DD: Internal refactoring, no behavior changes`
2. No need to update main documentation sections

**Completion pattern:**
```
✅ Implementation complete
✅ Tests passing
📝 Next step: Update {doc_path}

Proposed documentation changes:
- [Section]: [What changed]
- Changelog: [Brief entry]

Proceed with documentation update?
```

## Handoff to `/vdm:docs-distill` — the synthesis layer

This skill owns the **fragment** layer: it makes sure each change is written
down *somewhere*. It does not — and cannot — answer whether what got written
down is **systematized**. Ten feature docs can each arrive at the correct
address and still support no conclusion about commonality. That question belongs
to `/vdm:docs-distill`, which owns the synthesis layer.

The two skills do not compete for a moment. This one fires per change, before
completion. `docs-distill` fires on **drift** — a state that persists from the
edit that caused it until the rebuild that clears it — and before a work-phase
crystal is cut. Different triggers; both must happen.

**Hand off in this direction** whenever you write or update a feature doc that a
synthesis document declares in its `covers:` — that synthesis is now stale by
construction:

```bash
Bash(command='bash "${CLAUDE_PLUGIN_ROOT}/scripts/distill-scan.sh" --drift', ...)
```

Non-empty output ⇒ append to the Phase 3 report:

```
🧪 Synthesis drifted (the summary view is older than what it covers):
  - docs/model/architecture.md ← docs/features/webhooks.md
    → /vdm:docs-distill — synthesis is REBUILT, not appended to
```

**The reverse direction exists too, and it matters more:** while rebuilding a
synthesis, `docs-distill` hits a capability that nothing documents — you cannot
synthesize over emptiness — and hands off *back here* to write the missing
fragment first. Synthesis is what exposes the missing fragments; expect to be
called that way.

## Documentation Structure

### Recommended structure (propose if absent):
```
docs/
├── features/           # Product documentation (user-facing)
│   ├── {feature}.md    # One file per feature
│   └── ...
└── llm/                # Technical documentation (LLM/dev-facing)
    └── {topic}.md      # Patterns, architecture, conventions
```

### Adaptive behavior:
- If project uses `docs/features/` — follow that convention
- If project uses flat `docs/` — work with it, don't force restructuring
- If project has only `README.md` — suggest when docs would add value, don't insist
- If project has custom structure — map it and work within it

## Cross-Language @see Convention

Link code to documentation using language-appropriate annotations:

| Technology | Format |
|------------|--------|
| PHP | `/** @see docs/features/reminder.md */` |
| JavaScript/TypeScript | `/** @see docs/features/auth.md */` |
| Python | `# @see docs/features/analytics.md` |
| Twig/Jinja | `{# @see docs/features/templates.md #}` |
| HTML | `<!-- @see docs/features/ui.md -->` |
| YAML/Config | `# @see docs/features/config.md` |
| Go | `// @see docs/features/api.md` |
| Rust | `//! @see docs/features/core.md` |
| Shell | `# @see docs/features/cli.md` |

## Feature Documentation Templates

When creating new documentation, use the templates from this plugin:

**Location:** `${CLAUDE_PLUGIN_ROOT}/templates/`

| Template | Purpose | Target |
|----------|---------|--------|
| `feature-template.md` | User-facing feature docs | `docs/features/{feature}.md` |
| `llm-template.md` | Technical/LLM guidance | `docs/llm/{topic}.md` |

Copy the appropriate template and fill in the placeholders.

## Integration with TodoWrite

When creating task lists for feature work, always include documentation:

```
⏳ Implement {feature change}
⏳ Add/update tests
⏳ 📝 Update {relevant_doc_path}
```

## Quality Gates

**Task is NOT complete until:**
- [ ] Code changes implemented and working
- [ ] Tests pass (confirm behavior change or preservation)
- [ ] Relevant documentation reflects current product state
- [ ] Bidirectional links verified (code @see → docs, docs → code)
- [ ] No new `docs/llm/` orphans — every file in `docs/llm/` has a discovery hook (CLAUDE.md ref, source-code comment, feature-doc link, or sibling LLM ref); `PROJECT_CHANGELOG.md` mentions don't count
- [ ] No synthesis left drifting — if a synthesis document declares a doc you touched in its `covers:`, hand off to `/vdm:docs-distill` (it is rebuilt, not appended to)

## Priority Levels

| Documentation Type | Priority | When to Update |
|-------------------|----------|----------------|
| Feature/product docs | 🔴 HIGH | Any product capability change |
| Technical/LLM docs | 🟡 MEDIUM | Technical pattern changes, architectural decisions |
| Code `@see` links | 🟢 NORMAL | When creating new files or major refactoring |

## Examples

### Example 1: Adding a new command parameter

```
📋 Feature: /remind → docs/features/reminder.md
   Key files: Commands/ReminderCommand.php, ReminderTrait.php

Working on: Adding --priority flag to /remind command

✅ Implementation complete
✅ Tests passing
📝 Updating docs/features/reminder.md:
   - Usage section: Added --priority parameter documentation
   - Changelog: 2026-01-15: Added priority flag for reminder urgency levels
```

### Example 2: Project with flat docs structure

```
📋 Deep discovery results:

Changed: src/stripe/webhook.ts, src/stripe/config.ts
@see found: src/stripe/webhook.ts → docs/stripe-setup.md

🔴 Must update:
  - docs/stripe-setup.md — references old webhook URL format, you changed endpoint path
  - .env.example — add STRIPE_WEBHOOK_SECRET

🟡 Review:
  - README.md — "Stripe Integration" section, verify setup steps still accurate
```

### Example 3: Refactoring without behavior change

```
📋 Feature: /pocket → docs/features/pocket.md
   Key files: Service/Pocket/PocketService.php

Working on: Extracting authentication logic to separate class

✅ Refactoring complete
✅ All tests passing (behavior unchanged)
📝 Updating docs/features/pocket.md:
   - Changelog only: 2026-01-15: Internal refactoring, no behavior changes
```
