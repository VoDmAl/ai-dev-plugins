# cc-vdm-plugins — Project Notes

Three plugins (`vdm`, `vdm-git`, `vdm-comms`) live under `plugins/`. They run under multiple AI coding harnesses — Claude Code (primary) and Qwen Code (via `qwen-extension.json`).

## Scope of this CLAUDE.md

**This file applies only when developing this repo** — i.e. when working on the plugins themselves. The plugins ship to user projects via the marketplace; in those projects, only the plugins' SKILL.md files (`plugins/*/skills/**/SKILL.md`) and registered hooks (`plugins/*/hooks/hooks.json`) govern assistant behavior. *This* `CLAUDE.md` is **not** loaded there.

Practical consequence:
- Rules below describe how to work safely **inside this repo**.
- The plugins' contracts with downstream user projects live in `plugins/*/skills/**/SKILL.md` and the registered hook scripts. If a behavior needs to apply at user-time, it must be declared there, not added here.

## Read first: how the suite is put together

`docs/model/suite.md` — **the synthesis layer for this repo.** Answers what the suite *is as a
system*: why every mechanism (crystal, docs-distill, the pre-commit gates) turned out to have the
same shape — soft until named / binding once named, every signal a comparison of two artifacts on
disk, no state anywhere. Read it **before adding a new mechanism**: the usual outcome is that you
don't need a new gate at all, only a new way to *name* the obligation in a form an existing gate
already understands.

Kept honest by the drift signal — `bash plugins/vdm/scripts/distill-scan.sh --drift` (use
`--drift-all` when actually rebuilding: the plain form caps the input list and says so). It is rebuilt,
not appended to.

Its neighbour `docs/llm/soft-guidance-vs-deterministic-gates.md` answers a different question — *when*
a soft rule has earned promotion to a gate. That one is about the decision; `suite.md` is about the
structure.

## 🔴 Read second: не всё, что мы придумали, должно ехать отсюда

**Каждое улучшение в скиле обязано пройти через один вопрос, ДО того как оно написано:
это поведение внутри акта — или утверждение о репозитории? Второе распространяется через
`vdx`, а не через плагин.**

Разделение (граница, а не предпочтение):

| | `vdm` / `vdm-git` | `vdx` |
|---|---|---|
| Предмет | **акт**: ассистент пишет файл, коммитит, начинает сессию | **состояние репозитория**: как он устроен, что в нём проволочено |
| Момент | внутри сессии, в реальном времени | по требованию / периодически, поперёк всех репозиториев |
| Установка | харнесс регистрирует хуки сам — установить нечего | инструмент запускают снаружи, он и есть установка |
| Форма правила | «когда происходит X → сделай Y» | «в этом репозитории должно быть так-то» |

**Признак, по которому видно, что затея уехала не туда:** если формулировка улучшения
начинается со слов «в каждом репозитории должно быть…», «проверить, что проект настроил…»,
«собрать по всем проектам…» — это `vdx`. Плагин не имеет права на такие утверждения: он
живёт внутри одного проекта, ничего не знает про остальные, и **у него нет момента, в который
такую проверку можно выполнить** — акт, к которому её привязать, не наступает.

Это не теория. Единственный механизм суиты, потребовавший установки (pre-commit-бэкап
crystal-гейта), оказался единственным, который не работал нигде, и мы **измерили это неверным
методом** — по наличию файла хука. Разбор: `docs/model/suite.md` → «Две поверхности, намеренно
продублированные», и `docs/llm/soft-guidance-vs-deterministic-gates.md` → анти-паттерн
«Counting a gate as wired because its file is present». Проверку унёс к себе `vdx doctor`
(правило `git-hooks`), и это правильное место: активация — свойство машины и клона, а не
репозитория, поэтому она даже не ось рубрики.

Практика на каждый раз, когда рука тянется добавить в плагин ещё один гейт:

1. Сформулировать улучшение одной фразой.
2. Если фраза — про репозиторий, а не про акт: **не писать код здесь**. Отправить постановку
   агенту `vdx` через `/vdm:intercom send vdx <slug>` и записать это как решение в кристалле.
3. Если фраза — про акт, но реализация требует, чтобы пользователь что-то у себя прописал:
   это гибрид, и он разваливается по шву. Разделить: поведение — сюда, требование
   проволоченности — в `vdx`.

Гейта у этого правила нет и быть не может (оно про выбор до написания кода, а не про артефакт
на диске). Поэтому оно здесь, наверху, и поэтому его надо перечитывать, а не помнить.

## Critical Rules (this repo only)

Each rule is paired with a deterministic gate — see `docs/llm/soft-guidance-vs-deterministic-gates.md` for why we layer rules and gates rather than relying on either alone.

1. **Bump the plugin version on any change inside `plugins/X/`.** Editing anything under `plugins/vdm/**` or `plugins/vdm-git/**` requires:
   - a bump in `plugins/X/.claude-plugin/plugin.json` (semver: PATCH for fixes, MINOR for new behavior, MAJOR for breaking changes);
   - a matching bump of the `plugins[].version` entry in `.claude-plugin/marketplace.json` so the catalog advertises the new version;
   - a `PROJECT_CHANGELOG.md` entry.

   Enforced at commit time by `scripts/check-version-bump.sh` via `.githooks/pre-commit`. The gate runs two passes: (a) conditional — staged plugin file changes require a plugin.json bump; (b) unconditional — `plugin.json` ↔ `marketplace.json` parity is asserted regardless of staging.

2. **Every long-lived doc must have a discovery hook.** Two families, one rule: every `docs/llm/*.md`, **and every synthesis document** (any `.md` declaring `covers:` — e.g. `docs/model/suite.md`) — of either, only what git does not ignore: a local-only draft has no clone to be found in. A hook is a CLAUDE.md ref, a source-code @see comment, a `docs/features/` ref, a sibling `docs/llm/` ref, or a reference from a synthesis document; `PROJECT_CHANGELOG.md` mentions don't count. Without one the doc is invisible to future sessions, because only `CLAUDE.md` is auto-loaded — the file is then *current and unreachable*, the worst state available. Synthesis docs are in scope for a non-obvious reason: they are **not** rescued by the drift signal, since a synthesis whose inputs never change never drifts and so never gets surfaced. Enforced inside this repo by the `orphan-guard` `PostToolUse` hook (`plugins/vdm/scripts/orphan-guard-hook.sh`) — i.e. by the plugin's own user-time hook, which we benefit from while developing here. Periodic audit via `plugins/vdm/scripts/check-doc-orphans.sh` (also called by `/vdm:docs-sync` Phase 1.5).

3. **Keep every mirrored `lib/` file byte-identical across the plugins that carry it.** The
   invariant is per file, not per plugin: a file present in two or more `plugins/*/lib/`
   directories must match byte-for-byte, modulo the cross-reference comment that names a
   sibling. A plugin carrying a subset is legal; a single-copy file is a note, not a
   failure. Enforced by `scripts/check-lib-sync.sh` via `.githooks/pre-commit`.

4. **No dev-tree paths in user-time files.** Inside `plugins/*/skills/**/SKILL.md` and `plugins/*/templates/*.md`, references to scripts/lib/hooks/templates must use `${CLAUDE_PLUGIN_ROOT}/...`, not `plugins/X/...` (any plugin name — the gate does not enumerate them) — the latter only resolves inside this dev clone, not in a user project. And where the path is **invoked** (a fenced block, a line that opens with it, an inline span with arguments), the root is quoted: `"${CLAUDE_PLUGIN_ROOT}/scripts/x.sh" --flag` — unquoted, an install path with a space splits in the shell. A name in prose stays unquoted. Enforced by `scripts/check-skill-paths.sh` via `.githooks/pre-commit` (runs on every commit).

5. **Workitem completion discipline (crystal gate).** Any file under `docs/tasks/<slug>/workitem.md` (or flat `docs/tasks/<slug>.md`) with frontmatter `status: in-progress` must have zero `- [ ]` checkboxes before transitioning to `status: done`. This generalizes "completion discipline" — every unchecked checkbox is an open obligation, not only items inside `## Sidetracks`. Five resolution paths (resolve / migrate / cancel / defer / promote-to-stem) per Decision Log #9 in `docs/tasks/crystal-design/workitem.md`. Enforced in three layers (Decision Log #7): (a) PreToolUse hook `crystal-completion-guard` in the `vdm` plugin (primary, fires on Write/Edit/MultiEdit of any workitem); (b) Stop hook `crystal-stop-reminder` (visibility); (c) `.githooks/pre-commit` Gate 4 — `scripts/check-crystal-completion.sh` — for IDE-direct edits that bypass the assistant. Same backup ships in `vdm-git` for downstream projects. A status flipped through Bash (`sed -i`, python) meets none of (a): since vdm 2.63.0 `crystal-lint.sh --bash-hook` names it after the command, against HEAD (late-grow DL #8) — since vdm 2.109.0 only a file that changed while a shell command of the session ran.

6. **Never infer a workitem's shape from a neighbouring file.** The only sources of the canonical form are `plugins/vdm/templates/workitem-template.md` and `/vdm:crystal-grow` (which inlines the skeleton, so one read suffices). A repo's `tasks/` tree holds two populations that look canonical and are not: files imported by `crystal-migrate` from a pre-crystal era, and files written under an *older* canon — `## Текущая модель` only entered the template on 2026-07-13, so four of this repo's six workitems predate it. Nearest-neighbour is cheap and usually right; here it is systematically wrong, and nothing in the neighbour says so.

   Corollary — **canon is a floor, not a ceiling**: missing required sections/keys are violations, extra ones never are. That is what lets a host repository impose its own frontmatter conventions without conflicting with the template.

   Enforced by the `crystal-lint` `PreToolUse` gate (`plugins/vdm/scripts/crystal-lint.sh --pre-hook`) — again the plugin's own user-time hook, which we benefit from while developing here. It compares the file before and after the edit: the structure is owed in full at every edit, a Decision Log entry or a `due:` date only where the edit adds it, a file that did not exist owes all of it (crystal `canon-gate-scope`). The canon is *derived from the template at every run* rather than hardcoded, so the two cannot drift. Scope is non-terminal workitems only: a `done` workitem is a historical record, and retro-fitting it to a newer canon falsifies it exactly as `touch`ing a synthesis doc falsifies its `observed:`. Audit with `bash plugins/vdm/scripts/crystal-lint.sh --all`; print the live canon with `--print-canon`. Red tests: `tests/crystal-lint.test.sh` (also asserts the skill's inlined skeleton still matches the template) plus the crystal-canon block in `tests/gates.test.sh`.

   Second surface: `.githooks/pre-commit` Gate 5 runs `plugins/vdm/scripts/crystal-lint.sh --staged`, which lints the **staged** blob against `HEAD` the same way and so catches IDE-direct edits the `PreToolUse` gate never sees. Third surface (vdm 2.63.0): `crystal-lint.sh --bash-hook` on PostToolUse(Bash) lints, after a command that names a workitem, every workitem differing from `HEAD` that changed while a shell command of the session ran — the assistant's own writes through python or `sed -i`; an old uncommitted file is not named on a read (vdm 2.109.0). It lives in the plugin rather than `scripts/check-*.sh` because the canon is a file, not a rule that could be restated here without becoming a second copy of it.

7. **Nothing that identifies anyone goes into this repository.** It is public, and its history keeps whatever was ever committed (crystal `public-repo-cleanup`). This holds in every committed file — code, tests and their fixtures, SKILL.md, workitems, `references/`, the changelog — and in every commit message:
   - examples are fictional: «Петров», «John Doe», `PROJ-123`, `example.com`. A fictional surname must not be a real one from the owner's address books; the gate checks that;
   - agents are named by role, and only where the interaction matters: `hq`, `program`, `command-center`, `access-layer`, `product`, `executor`. Only `echelon` (the access layer) and `vdx` go by name (DL #15, #16). The owner is «владелец»;
   - nothing of anyone's calendar, the owner's first: no event by name, no leave, trip or illness, no days somebody is away. A date moved for that is written as the new date, with no reason, whatever the letter it came in says (crystal `date-check`, DL #13);
   - no ticket keys of work trackers, no internal system names, no work e-mail; every commit is signed `Dmitry Vorobyev <dmitry@vorobyev.org>`;
   - another agent's brief is retold, not copied; its address goes into `Basis-detail`.

   Enforced by Gate 13 of `.githooks/pre-commit` (what the commit adds) and by `.githooks/commit-msg` (the message, the author, the committer), both through `scripts/pii-gate.sh`. A word that names no one passes by a line in `scripts/pii-allow.txt` staged in the same commit. The gate does not know machine names, other repositories' crystal slugs or their paths, nor who is away: those stay out by attention. Check a file before staging it: `uv run scripts/pii-scan.py files <path>`.

8. **A change to what the intercom agents execute comes with its eval.** The skill text (`plugins/vdm/skills/intercom/**`) and the lines `intercom.sh` prints are both executed: an agent follows a printed remedy as readily as a rule. A new rule of behaviour comes in the same commit as its case under `evals/intercom/` — red on the old text, green on the new — and the field case it was born from moves into that case's `case.yaml` instead of into the skill text; field cases already in the text move when their section is next edited. A change no agent can tell apart (a refactor, a typo) says so instead: `Эвал: не нужен — <причина>` in its `PROJECT_CHANGELOG.md` entry. Run the cases you touched on the new revision: `bash scripts/eval-intercom.sh <rev> --case <name> --runs 3` (~$0.2–0.6 a run). A full run (the session-start line names its price: about $32 for 42 cases on 2026-12-27) is the owner's word, and it is what `evals/intercom/stamp.json` records; the session-start line from `scripts/eval-stamp-check.sh` says when one is due — another model, another Claude Code minor version, a restructured core. The model is read from this project's last sessions (`scripts/eval-model.sh`), never written into the runner. An owner's answer other than a full run goes into `evals/intercom/owner-answer.json` with the model, version and size it was given at; the line then speaks only of what moved since. The stamp is written by a full run and by nothing else.

   Graders are claims too. The harness matches a `tool_used` grader's `input_match` against the tool input **as JSON**: anchor on the call — `(intercom[.]sh|[$][{]?NAME[}]?)[^ ]* +<subcommand>` — never on the words alone, which a letter's body carries as well. An address, a slug or a flag's place is written with `{{q}}` and `{{args}}` (`MACROS` in `scripts/eval-regrade.py`), not `[^|;&]*` by hand: an agent quotes the address and puts `;` in a title. An `llm` grader's text is tried on known answers, `<case>/judge/<grader>/<pass|fail>-*.md`, by `bash scripts/eval-judge.sh <suite>` (about a cent). A changed grader is re-scored on the kept fixtures before any paid run: `python3 scripts/eval-regrade.py --check`; fixtures come from a run kept with `--keep-temp` (`--from-result <results/dir>`).

   Enforced by Gate 14 (`scripts/check-eval-coupling.sh`: the skill or `intercom.sh` staged ⇒ `evals/intercom/` staged or an added `Эвал:` line) and Gate 15 (`scripts/eval-regrade.py --check` when a grader or a fixture is staged) of `.githooks/pre-commit`; red tests in `tests/gates.test.sh`, those of the runner, the model and the session-start line in `tests/eval-tools.test.sh`. Every suite of `evals/` runs through `scripts/eval-suite.sh <suite> <rev>`; `evals/brainstorm/` and `evals/wrap/` are the other two, and Gate 14 does not ask for them (`hq-lessons-core`, DL #22). Crystal `skill-evals-upkeep`.

## Authoring standard: agent-agnostic skill text

When writing prompts, hook output, or instructions inside `plugins/**/skills/**/SKILL.md` and `plugins/**/scripts/**`:

- **Don't hardcode the assistant's name** ("Claude", "Qwen", "GPT", etc.). The same files load under multiple harnesses, and naming one model implicitly tells the others "this isn't for you."
- **Use generic terms** instead: "the assistant", "the AI assistant", "you (the assistant)", or `Assistant:` as a label prefix.
- **OK to mention by name:** product-level harness names (`Claude Code`, `Qwen Code`) when describing where files live or which install path is used — e.g. `.claude/` vs `.qwen/`. That's harness, not agent identity.
- **Neutral about everyone else too.** A field case or an example names no person, no other agent and no work system: the lesson stays, the address goes — Critical Rule 7.

**Why:** plugins ship through multiple marketplaces; agent-agnostic text means a single source of truth and no per-harness forks. Caught during the v2.2.0 work — fix touched 5 files (guard SKILL.md, learn SKILL.md, learn-reminder.sh, hook output) where "Claude" had crept in.

## Commit Message Format

Subject-only, single line. **No body** — the detail belongs in `PROJECT_CHANGELOG.md` (one entry per change), not duplicated in the commit. The git-guard hook detects this section automatically when intercepting `git commit` and emits these rules to the assistant.

Prefix + short imperative, **≤ 80 characters** — a ceiling `git-guard-prepare` holds (`git-guard.subject-max: 80` in
`.claude/vdm-plugins.json`; vdm-git 2.18.0). The words alone did not hold it: the last 40 subjects had a median of
90 characters on 2026-10-08. How and why go to `PROJECT_CHANGELOG.md`.

| Prefix | Meaning |
|--------|---------|
| `[+]` | New feature |
| `[-]` | Bugfix |
| `[*]` | Improvement / refactor / docs |
| `[!]` | Structural / multi-faceted (feature + tooling + docs together) |

Recent examples — match this terseness:

```
[!] Add orphan-guard hook, discovery-hook enforcement, and new pre-commit gates
[+] git-guard: project-aware commit suggestions (v2.2.0)
[!] Add dev-time lib-sync enforcement via pre-commit hook and SessionStart warning
[*] Update README to clarify Qwen Code limitations and plugin behavior
[+] Add qwen-extension.json and document limitations of Qwen Code
```

## Dev setup (one-time per clone)

Activate `.githooks/` so the lib-sync pre-commit check runs locally:

```bash
git config core.hooksPath .githooks
```

A SessionStart hook in `.claude/settings.json` warns if this isn't set, but does **not** auto-fix `.git/config` — the activation gesture is left to the user.

If you see `[vdm-dev] Dev hooks not active in this clone…`, run the command above.

The PII gate (pre-commit gate 13 and `.githooks/commit-msg`) runs `scripts/pii-scan.py` through `uv`,
which installs the scanner's two dependencies into its own cache on the first commit — nothing lands in
the work tree. `uv` must be on PATH once per machine (`brew install uv`); without it the gate blocks and
says so. Both machines the owner works on have it (2026-10-03).

## Where things live

- `plugins/vdm/` — core plugin (docs-sync, docs-distill, learn, changelog, crystal-*, intercom skills)
- `plugins/vdm-git/` — optional git safety plugin (guard skill)
- `plugins/vdm-comms/` — optional meetings/correspondence plugin (meetings, index skills)
- `plugins/*/lib/` — **mirrored** config helpers. The invariant is per FILE: every file
  present in two or more plugins must match byte-for-byte (modulo the cross-reference
  comment naming a sibling). A plugin may carry a subset — a plugin with no crystals has
  no business vendoring `crystal-path.sh` — and a single-copy file is reported as a note,
  not a failure. Drift-checked by `scripts/check-lib-sync.sh`.
- `scripts/check-lib-sync.sh` — manual run of the drift check
- `.githooks/pre-commit` — runs the drift check before any commit that stages `plugins/*/lib/**`
- `scripts/ensure-githooks.sh` — SessionStart warner (warn-only check that `core.hooksPath=.githooks`)
- `scripts/pii-scan.py` — finds people, work identifiers and agent names in what this repo publishes
  (`tree`, `index`, `history`, `files <path>`), against the owner's address books read at run time.
  Check a file that quotes anyone with `uv run scripts/pii-scan.py files <path>` — never by grepping
  for names you already know. `scripts/pii-allow.txt` is its public allowlist, grown by review.
- `scripts/pii-gate.sh` — the scanner as a gate: `index` from the pre-commit (gate 13), `message` from
  `.githooks/commit-msg`. Every finding blocks with its remedy; a disputed one goes to Jev through the
  access layer, whose answer picks the remedy and never lets the commit through. A word that names no
  one passes by a line in `scripts/pii-allow.txt` staged in the same commit. Red tests:
  `tests/pii-scan.test.sh`.
  Crystal `public-repo-cleanup`.

See `README.md` → Development for the full developer protocol.
