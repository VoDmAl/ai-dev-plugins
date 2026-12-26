---
title: "Orphan gate: Obsidian wikilink without .md counts as a discovery hook"
slug: orphan-guard-wikilinks
description: "find_hooks accepts [[path]], [[path|…]], [[path#…]] — not only the path with .md"
status: done
session-type: short-bug
created: 2026-11-23
last-updated: 2026-12-25
---

# Orphan gate: Obsidian wikilink without .md counts as a discovery hook

> A project agent whose repository is a notes vault opened in Obsidian edited a `docs/llm/` document, and the
> `orphan-guard` PostToolUse hook (vdm 2.85.0) blocked the move as an orphan, though that
> project's `CLAUDE.md` links the document in the vault's usual form — a wikilink without the
> extension. Parked here by the intercom session (2026-11-23) for the owner's main session.

## Назначение

`check-doc-orphans.sh` → `find_hooks()` searches for the target path **with** `.md` in all five
places (CLAUDE.md, source code, `docs/features/`, sibling `docs/llm/`, synthesis docs). In
Obsidian the canonical link omits the extension, so a document linked only by
`[[docs/llm/x|alias]]` is reported as current-and-unreachable and every edit of it is blocked.
The sender patched one link by hand (added `.md`); their `CLAUDE.md` and `docs/llm/` carry dozens
more of the same shape (their count, not re-measured here).

Success: in every one of the five places, these three forms count as a hook —
`[[<path without .md>]]`, `[[<path without .md>|…]]`, `[[<path without .md>#…]]` — and a bare
mention of the path without the extension still does not. Red test: a document referenced from
`CLAUDE.md` only by `[[docs/llm/x|alias]]` passes.

## Текущая модель

**Done 2026-12-25 (vdm 2.112.3):** the three bracketed forms, and the alias as a table writes it, count in all five places; a bare path without
`.md` still does not (DL #2, #3). Both sidetracks are closed: no field case. Below — how it looked before.

- Defect reproduced locally (DL #1): scratch repo, `CLAUDE.md` = `Rule 4: [[docs/llm/x|разбор]]`
  → `check-doc-orphans.sh --file docs/llm/x.md` exits 1 «orphan»; control with
  `[[docs/llm/x.md|разбор]]` exits 0.
- Cause, read in code: `find_hooks()` sets `needle="$target"` and every search is `grep -F` of
  that one string — `plugins/vdm/scripts/check-doc-orphans.sh`, function `find_hooks`
  (≈ lines 244–318 at vdm 2.85.0). `orphan-guard-hook.sh` only routes a file path into it, so
  one fix covers the hook, the audit and `/vdm:docs-sync` Phase 1.5.
- Shape of the fix (DL #2): derive `stem="${target%.md}"` and add three fixed-string patterns
  `[[${stem}]]`, `[[${stem}|`, `[[${stem}#` as extra `-e` arguments **inside the existing grep
  calls** — no new process per pattern (gate cost is a defect). An embed `![[…]]` matches the same
  patterns for free. The sibling exclusion `grep -vF "$target"` stays as it is.
- Not in scope unless decided: Obsidian's shortest-path form `[[x]]` with no directory
  (Sidetrack #1) and a vault root that is not the git toplevel (Sidetrack #2).

## Decision Log <!-- crystal-lint: optional -->

### #1 / 2026-11-23 / The defect is real and sits in find_hooks, not in the hook

**Source:** assistant
**Basis:** observed
**Basis-detail:** reproduced 2026-11-23 in a throwaway repo in the session scratchpad
(`git init` + `git add`, no commit): `docs/llm/x.md` with `CLAUDE.md` containing only
`[[docs/llm/x|разбор]]` → rc=1 «orphan — docs/llm/x.md has no discovery hook»; same with
`[[docs/llm/x.md|разбор]]` → rc=0 «✓». Transcribed rather than stored — two lines of input, two
exit codes, nothing lost in retelling. The brief itself: intercom store,
`~/.claude/vdm/intercom/ai-dev-plugins/_done/orphan-guard-wikilinks.md` (2026-11-23); the
sender's own document is not named here (another repository's path).
**Context:** the brief named `find_hooks()` and the `.md` needle as the cause; a field report's
cause is second-hand until re-measured.
**Why:** re-measured with a control that must pass, so the red is the missing form and not a
broken fixture.
**Implication:** the fix lives in one function of `check-doc-orphans.sh`; the PostToolUse hook,
the periodic audit and docs-sync Phase 1.5 all inherit it.

### #2 / 2026-11-23 / Three bracketed forms, never the bare stem

**Source:** assistant
**Basis:** inferred
**Basis-detail:** the three forms are the brief's ask; agreed by reading the comment above
`find_hooks` («The categories stay DELIBERATELY NARROW») — a bare `docs/llm/x` substring would
also match `docs/llm/x-old.md`, a prose mention, a path in a log line. Not checked: how often the
bare stem appears in this repo or the sender's in a non-link sense; no corpus measured.
**Context:** options were (a) the three bracketed forms, (b) the bare path without extension,
(c) a regex over any `[[…]]` resolving to the target.
**Why:** (a) keeps grep `-F` and the existing call count; (b) widens the gate to passing mentions,
the exact thing the narrow categories exist to reject; (c) needs a resolver and a process per
link for a case nobody has reported.
**Implication:** the test needs a control — a bare `docs/llm/x` mention without brackets stays an
orphan — or the fix could quietly become (b).

### #3 / 2026-12-25 / A fourth pattern: the alias inside a Markdown table

**Source:** assistant
**Basis:** observed
**Basis-detail:** counted 2026-12-25 over `CLAUDE.md`, `docs/llm/` and `docs/features/` of the 53 projects on this machine that have a `CLAUDE.md`: links to
`docs/llm/` or `docs/model/` without `.md` — 26 with `#`, 21 plain, 5 with an alias, 2 with the alias's pipe escaped, `\|`. The regex reads this one path
shape; other folders were not counted.
**Context:** DL #2 named three forms; a table needs its pipe escaped.
**Why:** it is the same link, written where the other form breaks the table, and it costs one more pattern in the same grep.
**Implication:** four patterns, each held by a mutant; the controls add a bare `docs/llm/x|…` and `docs/llm/x#…`, without which the opening bracket was held by no test.

## Sidetracks

### #1. Shortest-path wikilink `[[x]]` without the directory

**Возникло в:** Текущая модель — scope
**Описание:** Obsidian resolves `[[x]]` / `[[x|…]]` by a unique basename anywhere in the vault.
The brief does not ask for it, and accepting it needs a uniqueness check (two `x.md` → no hook).
Decide only if a field case shows it.

**Status:** closed 2026-12-25 — not needed: no field case since 2026-11-23

### #2. Vault root that is not the git toplevel

**Возникло в:** Текущая модель — scope
**Описание:** wikilink paths are vault-relative; `find_hooks` targets are repo-relative. In a
repo where the vault is a subdirectory, `[[docs/llm/x]]` would be `[[<sub>/docs/llm/x]]` from the
repo's point of view, or the reverse. The sender's vault is its repo root (assumed from the brief,
not checked). Leave until a field case.

**Status:** closed 2026-12-25 — not needed: no field case since 2026-11-23

## Next actions

- [x] Red section in `tests/check-doc-orphans.test.sh`: `CLAUDE.md` with only `[[docs/llm/x|alias]]`
      → ✓; same for `[[docs/llm/x]]` and `[[docs/llm/x#section]]`, and for one of the other four
      places (a sibling `docs/llm/` doc); control — a bare `docs/llm/x` without brackets stays
      orphan. Grep the suite for `commit` before running it.
- [x] Implement in `find_hooks()` per Текущая модель: three extra `-e` patterns in the existing
      grep calls of all five places, no new process.
- [x] Mutant check: drop the new patterns in a copy of the plugin dir, see the new section go red
      on its message, with an unmutated control.
- [x] vdm PATCH bump (`plugin.json` + `marketplace.json`) and a `PROJECT_CHANGELOG.md` entry.
- [x] Sidetrack #1: accept the shortest-path `[[x]]` with a uniqueness check, or close the card
      as not needed — decided when the main fix lands
- [x] Sidetrack #2: vault root below the git toplevel — handle, or close the card as not needed —
      decided when the main fix lands
- [x] Outcome to the program agent: `intercom reply orphan-guard-wikilinks --done "<what was done>" --link <url> --ball "<who holds the ball — what ⏰ date>"` — when: the fix is committed in a vdm release (sent 2026-12-25)

## References

- Brief (not copied — another agent's text, retold above): intercom store,
  `~/.claude/vdm/intercom/ai-dev-plugins/_done/orphan-guard-wikilinks.md`, 2026-11-23.
- Code: `plugins/vdm/scripts/check-doc-orphans.sh` → `find_hooks`;
  `plugins/vdm/scripts/orphan-guard-hook.sh` (routes one path into it).
- Related, separate: `docs/tasks/crystal-lint-orphans-unversioned-workitem/`.
