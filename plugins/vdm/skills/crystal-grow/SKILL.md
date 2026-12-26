---
name: crystal-grow
description: "Start (or promote) a crystal — an in-repo workitem under <root>/<slug>/workitem.md that anchors long-running sessions and prevents loss of sidetracks, decisions, and deferred promises. Invoke BEFORE the first decision of work that will outlive the session, not at its implementation step: a plan of 5+ steps, 2+ questions to the user, the user answering a numbered list, an incident that will take more than today, or the thought «a crystal is needed — later» all mean now. Facts of the current work go into the crystal, not into memory. Name it by the task, not by the current step."
license: MIT
---

# crystal-grow - Start or Promote a Crystal

## Purpose

Creates a new workitem (full crystal) under the configured crystal root, or
promotes an in-flight shadow workitem to a full file-backed one. A crystal
captures three things a chat transcript loses under context pressure:

1. **Sidetracks** — observations and follow-ups that aren't the main goal.
2. **Decisions** — what was chosen, what was rejected, and why.
3. **Open obligations** — unchecked items that must be addressed before the
   workitem is "done."

The crystal-completion-guard hook enforces that the workitem cannot
transition to `status: done` while any unchecked `- [ ]` items remain
(Decision Log #4). The other three skills (`crystal-bud`, `crystal-cut`,
`crystal-cave`) operate on the file this skill creates.

## Three levels of depth (DL #12)

Not every session needs a workitem file:

- **Plain** — simple Q&A. Nothing persisted.
- **Shadow** — assistant tracks sidetracks in working memory; no file yet.
  Ready to promote on user request or when thresholds trip.
- **Full crystal** — file exists, frontmatter `status: in-progress`, gate
  active. This is what `crystal-grow` creates.

The assistant starts in **Plain**, escalates to **Shadow** at the first
scope-creep signal, and proposes promoting to **Full** when the auto-promotion
threshold for the current session type is reached.

## Auto-promotion threshold (DL #19)

The assistant classifies the session type from the first 1–3 user messages
(ambiguous → conservative default `other`). The user can override at any
time by editing the workitem's `session-type:` frontmatter — or by stating
intent explicitly ("давай заведём", "это большая задача", "сделаем PRD"),
which immediately promotes regardless of counter state.

| Session type   | Promotion trigger (shadow → full)                  |
|----------------|----------------------------------------------------|
| `brainstorm`   | immediate (1 sidetrack OR 2 tool calls)            |
| `prd-prep`     | immediate (from the first message)                 |
| `prd-work`     | already promoted (a workitem exists)               |
| `research`     | 4+ tool calls OR 2+ sidetracks OR 15+ min          |
| `short-bug`    | 6+ tool calls OR 3+ sidetracks OR 25+ min          |
| `maintenance`  | 8+ tool calls                                      |
| `review`       | 3+ sidetracks                                      |
| `docs-only`    | 5+ tool calls AND 2+ sidetracks                    |
| `other`        | 5+ tool calls AND 2+ sidetracks (conservative)     |

Counters live in the assistant's working memory only — there's no
state file. Restarting the session resets them; an active full crystal
survives because it's in `docs/tasks/`.

When the threshold trips, propose explicitly:

> Это похоже на `<session-type>` со сложностью выше порога. Предлагаю завести
> crystal: title=`<draft>`, slug=`<kebab>`. Содержимое shadow-сайдтреков
> сразу попадёт в Sidetracks. Создавать?

## Forced-promotion signals (override the counter)

DL #19 above handles *organic scope-creep* — start small, grow past a gate.
The signals below handle the opposite case: sessions *born* as planning
work, where the counter lags and the plan ends up in chat instead of
`workitem.md`. Any one triggers immediate promotion regardless of counter
state. When two or more co-occur, propose grow *before* the substantive
answer, not after.

### (1) Trigger-phrase whitelist — immediate `prd-prep` / `prd-work`

If the user's message contains any of these, classify accordingly and
propose grow:

- **RU:** «нужен план», «дай план», «давай менять структуру», «миграция X»,
  «оценить объём», «проведём X», «оцени изменения», «сначала план»,
  «сделаем PRD», «распиши что будем менять», «разложи по этапам».
- **EN:** «I need a plan», «let me see the plan», «migrate X», «restructure»,
  «estimate scope», «walk me through the changes», «break this down»,
  «PRD this», «scope this out», «start with a plan».

The list isn't exhaustive — any phrasing demanding a plan/PRD/scope/migration
artifact *before* the work qualifies. False-positive promotion is cheaper
than false-negative loss.

### (2) Step-0 reflex — before the substantive answer

Before drafting a plan-shaped response, ask: «Если я отвечу сейчас — ответ
попадёт в `workitem.md` или останется в chat?» If "stays in chat" *and* the
response is plan-shaped, stop and propose grow first. Then write the
substantive answer *into* the new workitem, not the chat.

Temporal order matters. The DL #19 flow says "when the threshold trips,
propose explicitly" but doesn't specify *before vs. after* the first
substantive answer. The first answer *is* the plan; if it lands in chat,
the plan is born homeless and the next compaction takes it.

### (3) Plan-shape anti-pattern — ≥5 / ≥3 / ≥2

If a chat draft contains **any** of:

- ≥5 steps (numbered/bulleted procedure)
- ≥3 architectural decisions (this-vs-that with rationale)
- ≥2 HITL questions for the user

— that draft is already a workitem. Stop, propose grow, continue *in-file*.
The next compaction collapses 5 steps to one synopsis sentence, decisions
to "discussed alternatives", HITLs to "some open items remained". The cost
of *not* relocating is the cost of the next compaction.

### (4) Context-pressure escape valve

If the visible conversation crosses ~50% of the context window with no
workitem for the current line of work, auto-propose grow. Frame as
defensive, not procedural:

> Контекст наполнился ~50% без workitem'а. Следующая компактизация съест
> decisions и побеги — останется только сводка. Предлагаю завести crystal
> сейчас. Slug?

### (5) Path reflex — the trigger on the ACTION, not on the session

Signals (1)–(4) all describe a *shape of session*. They miss the opposite case
entirely: a session that is not planning anything, in which you nonetheless
decide to park a leftover and write a file. That is a grow, and none of the
counters know it.

So make the trigger the write itself:

> **You are about to write a file at a path matching `<root>/<slug>/workitem.md`
> → that is a grow. Run this procedure, even if the session is maintenance and
> no counter has ticked.**

Path, not intent. "I'm just parking this" is exactly the state in which the
procedure gets skipped, because the file feels like a by-product rather than a
deliverable. It isn't: the moment it lands under a crystal root it is a workitem
that other sessions will read, `crystal-cave` will list, and `crystal-cut` will
gate.

Field report (`executor`, 2026-08-22): during a maintenance session an
agent parked a backlog item, wrote `tasks/orphan-attachments/workitem.md`
without invoking this skill or reading the template, and reconstructed the shape
from a neighbouring file. The result had none of the required sections and a
Decision Log written as prose. Signals (1)–(4) were all silent, correctly — the
session genuinely was not planning work. Only the path was evidence, and nothing
was watching it.

A `PreToolUse` gate (`crystal-lint.sh --pre-hook`) now stops this write: the
edit does not happen until the file has the canonical shape. Treat that as the
backstop, not the mechanism: getting it right on the first write costs nothing,
while being refused costs a second attempt.

**What the gate asks of an edit.** It compares the file before and after:

- **The structure, in full, at every edit** — required sections and frontmatter
  keys. An empty section is enough: adding one asserts nothing. A workitem that
  lacks one owes it at its next edit, whatever that edit is about, so add the
  section in the same edit.
- **In the Decision Log, only the entries the edit adds** carry every field and a
  `Basis` from the taxonomy. Entries already in the file are not checked: the log
  is append-only, and writing a `Basis` into a past entry would be inventing it.
  An entry is known by its number, so fixing a typo in a past heading is not a
  new entry. A new entry under a host's own numbering (`### D-12 / …`) is written
  in the canonical form all the same.
- **A file that did not exist owes everything**, whatever its status — a
  workitem born `done` has no record to protect.

`crystal-schema: legacy` still exempts the whole file; it is the mark
`/vdm:crystal-migrate` puts on an import. The same comparison runs at commit time
against `HEAD` (`crystal-lint.sh --staged`) where a project wires it.

### (6) Decisions arriving as answers

The phrase list in (1) catches a user who *asks* for a plan. Decisions more
often arrive as *answers*: you asked numbered questions, and the user replies
«1. Да 2. Делаем 3. Да 4. Окей». Every one of those answers is a
Decision Log entry. If there is no crystal to write it into, the grow is
already late — propose it in the same turn.

### Three ways the grow gets deferred

Each looks like a reason; none is.

- **«Кристалл нужен, заведу на шаге реализации».** If your own reasoning says
  a crystal is needed but later, the grow is now. A crystal holds the
  decisions being taken, not only the work to come, and the first decisions
  are the ones taken before any implementation.
- **Memory instead of the crystal.** Writing the facts of the current work — the
  inventory, the plan, decisions awaiting an answer — into the project's memory
  is a grow signal. Memory is about the project; the crystal is about the work.
  The changelog entry of a closed block and a document are no substitute
  either: none of them holds open obligations between blocks.
- **An incident.** Urgency is not a reason to defer. An incident produces
  decisions and failed attempts fastest of all. The minimum is the skeleton —
  title, purpose, the first entry — in the first minutes.

Field report (an infrastructure agent, 2026-10-21): a question about a critical
vulnerability grew into several days of work. The second answer was a
five-step plan with four questions; the reasoning said «a crystal is needed — at
the implementation step»; the facts went into memory; three commits were
prepared before the user asked «we are working in a crystal, right?». Eleven
Decision Log entries and ten sidetracks were then rebuilt from the chat. Every
signal above had fired — but this body is in context only once the skill is
invoked, which is why the description line now carries them, and why (7) exists.

### (7) The backstop — a Stop hook outside any crystal

Text, here or in the description, does nothing until it is read.
`crystal-grow-nudge.sh` runs at **Stop**: when an answer has ≥2 questions to
the user, or ≥5 numbered steps and at least one question, and **this session**
has written into no workitem (with a tool or through Bash) and not run this
skill, it asks once per conversation — through `additionalContext`, so you
receive it and the turn continues — whether the work belongs in a new crystal
or an active one. Answer it: propose the grow, record the decision in the
active crystal, or say in one line that the work does not outlive the turn.

The condition is the session's, not the repository's: of 116 crystal births
measured since 2026-09-15, 8 began with the user asking, and every one of those
repositories already had active crystals. Steps alone do not count: in its
first four days in the field all five answers that fired on steps with no
question were reports. Off with `crystal.grow-nudge: false`.

### Why "forced" matters

DL #19 is *organic-creep detection*: fires when a session that started
small grew past a counter. The signals above are *first-sight
detection*: fire when the session was *born* as planning. Both modes are
real and need separate hooks. Field report (the session that shipped
multi-root): all four signals were overdetermined from message #1 —
explicit «давай проведём миграцию», explicit «сначала нужен план», 5+
steps in the first substantive response, 2+ HITLs in that same response.
Yet counter-based logic kept the workitem in shadow for three turns
because no *counter* threshold had ticked. The plan was drafted in chat
when it should have been in `workitem.md` from the start.

## Working inside an active crystal (in-flight discipline)

`crystal-grow` is the *creation* skill, but the file it produces only earns
its keep if the assistant *uses* it during work. Field experience shows the
common failure mode: a session works on an active crystal for hours, makes
several architectural decisions, finds several побеги — and never opens
`workitem.md`. At the next context compaction the decisions collapse to
"discussed alternatives", the побеги collapse to "noted some follow-ups",
and the work that justified having a crystal at all dies in chat.

The four crystal-* skills are not just commands — they're a discipline. The
discipline runs *continuously* while a crystal is active, not only at
grow/cut moments. Two complementary hooks remind the assistant:

- `crystal-hydrate.sh` at **SessionStart** — surfaces the active workitem(s)
  with the source-of-truth reminder, and names crystals not in work — parked in
  the pre-work tier or paused — holding a promise past due: a pause does not move
  a date. An ordinary or focused session with a live HQ session of its project on
  this machine gets only the list; what waits and what is past due go to that
  session (/vdm:intercom → HQ sessions). A second line that opens with ✂ says the
  text was cut to what the harness delivers whole: `…` ends a shortened item,
  `+N more` counts those left out, and the command it names (`--full`) prints all.
- `crystal-capture-reminder.sh` at **UserPromptSubmit** — fires when source
  edits accumulate without workitem.md being touched (smart mode default;
  per-session throttle).

A third, `crystal-stop-reminder.sh` at **Stop**, is the user's status line —
the active crystals with open items. Its `systemMessage` reaches the user
only; you never see it.

Below is the explicit checklist the hooks are pointing at. Read it once
when working inside an active crystal — the discipline is small and
mechanical, but it has to *happen* every turn.

### What goes into `## Decision Log` (DL entry)

Anything chosen-over-alternative-with-rationale. Specifically:

| Trigger                                                | Why a DL entry matters                                            |
|--------------------------------------------------------|-------------------------------------------------------------------|
| Chose X over Y after weighing alternatives             | Future reader sees *why* X, not just that X happened             |
| Raised/lowered a threshold or tolerance                | Future reader otherwise sees a magic number with no context       |
| Deviated from an earlier plan in this same workitem    | Without it, the Next-actions list silently lies                   |
| User confirmed a non-obvious choice (validated, not corrected) | The validation is signal — preserves judgment, not just code |
| Single-instance exception to a documented rule         | Without it, the exception looks like inconsistency                |
| Dropped/cut work that was earlier listed as in scope   | Scope shrinkage needs to be explicit, not a silent disappearance  |

Format (mirrors live entries in the upstream design crystal —
`cc-vdm-plugins → docs/tasks/crystal-design/workitem.md`; that repo, not yours):

```markdown
### #N / YYYY-MM-DD / <short title>

**Source:** user | assistant | both
**Basis:** observed | user-stated | inferred | assumed
**Basis-detail:** <what was actually seen — or what this was derived from;
                  if inferred/assumed, what was NOT checked>
**Context:** <one paragraph — what was on the table>
**Why:** <one paragraph — the reasoning that selected this option>
**Implication:** <what changes downstream because of this choice>
**Cross:** см. Sidetrack #N (optional)
**Supersedes:** #N, #M (only when this entry overturns earlier ones)
**Superseded-by:** #N (added to an entry when a later one overturns it)
```

Do not write DL entries for: routine implementation steps, obvious choices,
mechanical refactors. The bar is "future reader, six months from now,
opening this file cold, would need this to understand the work."

### `Basis:` — what the decision *stands on* (not who made it)

`Source` records **who** decided. `Basis` records **what the decision rests
on** — and it is the field that makes an epistemic hole visible at the moment
of writing rather than after it has cost something.

| Value | Meaning | Trust |
|-------|---------|-------|
| `observed` | Seen with your own eyes in the **target system** — the report, the log, the dump, the actual response, the rendered page. | Load-bearing |
| `user-stated` | The user said so. Not independently verified. | Usually fine — but it is *their* claim, not your observation |
| `inferred` | Derived from an **adjacent** source: a config file, the code, the documentation, a schema. | **Suspect** |
| `assumed` | A default expectation. Nobody said it and nothing showed it. | **Suspect** |

The distinction that matters is `observed` vs. `inferred`, and it is subtle
precisely because `inferred` *feels* like knowledge. **A config describes what
a system was told to do. It does not tell you what the system actually does,
what else writes to the same place, or what was already there.** Reading a
config and concluding what exists in the live system is inference, not
observation — even when the config is authoritative, even when you are right.
The same trap holds for code (what it does when it runs ≠ what it looks like),
schemas (declared shape ≠ stored data), and docs (intent ≠ reality).

Rules:

1. **`Basis` is mandatory.** An entry without it is not a Decision Log entry.
2. **`inferred` and `assumed` must say what was NOT checked** in `Basis-detail`.
   "Derived from the config; not verified against the live system" is a complete
   and honest answer. The unverified part is the *point* of the field — hiding
   it defeats the purpose.
3. **Do not upgrade `inferred` to `observed` because it feels solid.** Confidence
   is not observation. If you did not look at the target system, the value is
   `inferred`, however obvious the conclusion.
4. **When an `inferred` entry is later verified**, do not silently edit it.
   Write a new entry (`Basis: observed`) that supersedes it — the history of
   having been unsure is itself signal.

#### Where `Basis` bites — and where it doesn't

`Basis` is not a quality score, and `observed` is not the goal. The field
constrains **claims about how some existing system actually behaves** — the
kind of claim that can be false without anyone noticing. It is nearly inert on
**preference decisions** (*what shall we build, what shall we call it, which
trade-off do we accept*), because there is nothing to observe: the basis of a
design choice genuinely **is** somebody's judgment.

A design or brainstorm crystal whose entries are honestly all `user-stated` is
not a crystal that failed the discipline — that is simply what the log of a
design conversation looks like. Do not manufacture `observed` where there was
nothing to look at; a fabricated `observed` is strictly worse than an honest
`user-stated`, because it spends the credibility the field exists to carry.

The field earns its keep the moment an entry asserts something *factual about a
live system* — what exists, what is already wired to what, what will happen if
this changes. That is the claim that gets acted on, and the claim that is
cheapest to be quietly wrong about.

For `user-stated`, a **verbatim quote is the ideal `Basis-detail`** — several
entries upstream (`cc-vdm-plugins → docs/tasks/crystal-design/workitem.md`)
already do this with an ad-hoc `**Quote:**` line. It preserves what was
actually said, rather than your
paraphrase of it — and your paraphrase is where their claim quietly becomes
your inference.

### Superseding a decision

The Decision Log is **append-only**. When a later decision overturns an earlier
one, do not delete or rewrite the earlier entry — it is the record of what was
believed and why. Instead:

1. Add the new entry with `**Supersedes:** #N` naming every entry it overturns.
2. Add `**Superseded-by:** #<new>` to each overturned entry — one line, in place.
   This is the *only* edit permitted to a past entry.
3. **Update `## Текущая модель`**, its «С чего браться» first. This is not optional. A supersede that leaves
   the live section stale has done half the job: the log now records the
   correction, but the file still *reads* as the old truth to anyone who does
   not replay the whole history.

An entry with no `Superseded-by:` is in force. Absence means active — which is
why existing entries written before this field existed remain valid as-is; no
backfill is needed.

> **Do not rename this to `**Status:**`.** It reads like the obvious name, and
> it is taken: sidetrack cards use `**Status:** open|deferred|…`, and the
> open-sidetrack parser (`audit_sidetracks_without_markers` in
> `${CLAUDE_PLUGIN_ROOT}/lib/crystal-path.sh`) discriminates DL entries from
> sidetrack cards on the documented invariant that **DL entries never carry
> `**Status:**`**. Reusing the token would also give one file two different
> `Status` taxonomies, which no reader should have to disambiguate by enclosing
> section.

Why the append-only log needs a live section: a crystal that runs for weeks
accumulates entries where #11 kills #6, #9 and #10. A reader opening the file
cold hits the **overturned** decisions first, in chronological order, and only
finds the corrections if they read to the end. `## Текущая модель` is the
answer to "if I read one section, which one tells me where things actually
stand?"

### What goes into `## Sidetracks` (побег)

Anything that surfaces during work and isn't the current main goal. See
`/vdm:crystal-bud` for the card format. Concrete triggers:

| Trigger                                                | Capture as побег because                                          |
|--------------------------------------------------------|-------------------------------------------------------------------|
| Adjacent code observation (TODO, smell, stale comment) | Loss would forfeit a found-while-here fix                         |
| Ecosystem block (lib X requires Y v8, breaks A)        | Future migration attempts will hit the same wall                  |
| "We should also..." / "later we'll need..."            | The "later" never comes back unless captured                      |
| Implicit dependency noticed mid-work                   | Documents the actual coupling, not the assumed one                |
| Failed attempt with useful diagnosis                   | Saves the next attempter from re-deriving why X didn't work       |
| Bug in tooling/dep with a workaround applied here      | Workaround needs context for future "is this still needed" review |

If unsure — capture. Bud is cheap; a missed бег is the whole reason this
suite exists.

### Per-turn cadence

The mechanical question to ask yourself at the end of each significant
work segment (not every turn — but anytime a real chunk landed):

> Что из того, что мы сейчас сделали или обсудили, нужно перенести в
> workitem.md? Decisions → DL. Observations → побеги. Closed Next-actions
> → flip `- [ ]` → `[x]`.

The capture-reminder hook will ask you this when source files are newer
than workitem.md. Treat its appearance as a contract reminder, not noise.

### Configuration

The hooks honor `crystal.capture-mode` in `.claude/vdm-plugins.json`:

| Mode        | Behavior                                                              |
|-------------|-----------------------------------------------------------------------|
| `smart`     | Default. Fires only when source edits accumulate without workitem touch, throttled per session (default 600s, override via `crystal.capture-throttle`). |
| `proactive` | Fires every UserPromptSubmit while an active workitem exists. Use during onboarding or when discipline isn't yet internalised. |
| `silent`    | Never fires. Use only after the discipline is fully internalised — the cost of a missed капчер is the cost of the suite. |

`smart` mode proves "work happened" by walking the tree for files newer than
the workitem. In a repo whose bulk is content rather than source — a note
vault, a media archive, a dataset — that walk is the entire cost of the hook,
and it can overrun the hook's time budget, at which point the harness kills it
and the reminder is silently discarded. Declare those subtrees:

```json
{ "crystal": { "capture-exclude": ["_import", "attachments"] } }
```

Paths are relative to the project root. Absent = scan everything except the
tooling names below. A code repo usually wants that, unless something that is
not code fills most of its tree: a framework cache, container volumes,
uploads. In one Symfony project `var/cache` held 21.8k of the 30.5k files
walked, and under vdm 2.46.0 its turns ended with a median 7 s wait;
`["var", "data"]` took the walk from 1–2.5 s to 0.04 s (2026-10-09).

The end-of-turn Stop reminder asks the same question with the same walk and
honours the same list (vdm 2.46.1). Before that it walked the whole tree once
per active crystal and ignored the list: on an eleven-crystal vault every turn
ended with up to 30 s of it. Tooling directories need no declaration — `.git`,
`node_modules`, `vendor`, `.claude`, `.serena`, `.obsidian` and Syncthing's
`.stversions` are pruned by name in both hooks.

**Entries are `find -path` globs, not plain prefixes.** `*` matches within a
path segment and `?` a single character, so one line can cover a family of
directories that a literal list would have to enumerate:

```json
{ "crystal": { "capture-exclude": ["_import", "projects/*/data", "projects/*/profiles"] } }
```

Worth spelling out because the glob support was there from the start and
undocumented, and the directories it is for — build output, caches, a browser
profile, a dataset — are usually the same ones `.gitignore` already lists. The
hook does **not** read `.gitignore`: answering "is this path ignored?" honestly
costs a worktree walk, which is the very thing being avoided here, so the
declaration is explicit. Copying the relevant lines across is a minute of work
and, in the field report this paragraph comes from, took the hook from 10.7s to
5.4s on its own — before any of the code fixes.

An entry containing a single quote is skipped (it would break the quoting of
the generated `find` expression); use a glob instead of quoting.

## Обещание со сроком — `(due: YYYY-MM-DD)`

Каждый сигнал этой суиты — сравнение двух артефактов на диске. У незакрытого
чекбокса второго артефакта нет, поэтому детектора «этот пункт протух» не
существует и **не может** существовать: сравнивать не с чем. Чек-лист выглядит
актуальным ровно до момента, когда его сверишь с хроникой вручную.

Недостающий артефакт — **дата, к которой пункт обещал быть сделанным**. Она
пишется в самом обещании — в строке чекбокса или в любой строке его
продолжения (строки под ним с бо́льшим отступом; пункт — это чекбокс вместе с
продолжением):

    - [ ] verify the event lands in GA4 (due: 2026-07-22)
    - [ ] verify the event lands in GA4 once the Friday deploy has had
          a week of traffic (due: 2026-07-22)

Тогда сравнение становится обычным, и просроченное видно при старте сессии и в
`/vdm:crystal-cave`, без нового гейта и без состояния где-либо.

**Срок в записи реестра обязательств читается так же.** `pending` из vdm-comms
пишет дату как `[due:: 2026-07-22]` (полная форма) или `⏰ 2026-07-22` (старая), и
агент, который ведёт оба списка, переносит её в кристалл как привык. Поле в
круглых скобках Dataview, `(due:: 2026-07-22)`, которое оставляет Obsidian Tasks, —
то же поле. Кристалл читает все четыре записи, переписывать не нужно. Новый срок в
кристалле — `(due: …)`.
`⏰ after: <событие>` даты не называет, и здесь это просто текст.

**Когда писать срок.** Не всегда — и это не послабление, а условие того, чтобы
сигнал был читаемым. Пиши, когда обещание зависит от наступления события с
известным временем:

| Признак | Пример |
|---|---|
| ждём, пока что-то доедет | «проверить метрику после выкатки» — выкатка в пятницу |
| ждём, пока накопятся данные | «сверить конверсию» — нужна неделя трафика |
| ждём чужой релиз / ответ | «перейти на v8, когда выйдет» |
| обязательство перед кем-то извне | «ответить агенту X» |

**Когда не писать.** «Переименовать функцию», «дочистить комментарии» — работа
без внешнего таймера. Выдуманный срок хуже отсутствующего: он превращает сигнал
в шум, а сигнал, которому позволено врать, перестают читать.

## Обещание, привязанное к событию, — `when:`

У части обещаний нет даты, но есть условие: «удалять начну, когда сойдутся все
30 файлов», «смержу, когда CI позеленеет». В чате такое обещание звучит так,
будто за событием кто-то следит. После ухода сессии не следит никто. Условие
пишется в самом пункте, вместе с командой, которая его проверяет:

    - [ ] удалить сайты с сервера — when: все 30 файлов на второй машине; check: `sha256sum -c list`

**Сессия — не событие.** «when: следующая сессия» или «основная сессия» никто не проверит, а
старт такой пункт пропускает, когда выбирает первый шаг (`▷`): готовая работа выглядит
ожиданием. Её пиши без `when:`; нужен день — срок или письмо.

**Время известно или человеку обещано сказать о сбое — к пункту ставится письмо.**
`intercom send <этот проект> <slug> --at <время UTC> --body <файл>` поднимет сессию к
сроку, а пункт называет его: `…; check: …; letter: <slug>`. Старт сессии тогда печатает,
когда пункт проверят, а не «nothing watches it»; письмо закрыто, снято или его нет —
пункт снова без присмотра, и строка это говорит. Какое время брать — `/vdm:wrap`, шаг 3.

Каждый открытый пункт с `when:` у активного кристалла печатается на старте
сессии отдельной строкой, с просьбой сначала проверить событие (wrap-skill
DL #15). Когда ожиданий много, строка укорочена до условия и срока, первыми стоят
мёртвое письмо и последний прошедший срок, а остальные названы числом и командой:
историю пункта пиши после `check:`, она уходит первой. Шаг, который трудно отменить, стоит за проверкой. Срок и условие
совместимы: `when: ответ подрядчика (due: 2026-11-01)`. При живой HQ-сессии
проекта на этой машине эти строки получает она, а не обычная и не focused.

**Сломанный срок — нарушение, отсутствующий — нет.** `(due: 22-07-2026)`,
`(due: скоро)` или `[due:: скоро]` выглядят проекцией и невидимы детектору;
это механизм, молча сузивший свою область. `/vdm:crystal-cave` называет такие
строки отдельно.

**Просроченное — не провал.** Дата прошла — значит нужно решение: сделать,
перенести дату явно, или снять обещание с записанной причиной. Молча оставить —
единственный вариант, который эта проекция и существует, чтобы исключить.

Полевой источник: `executor` через интерком, 2026-09-04 — пять пунктов
блокирующего хвоста простояли неотмеченными полтора месяца, а назначенная
проверка не была сделана шесть недель, потому что заметить это было нечем.

## Pre-action gate — before anything irreversible

> **Кристалл защищает не только своё закрытие, но и прод.** Нельзя совершать
> необратимое действие, опираясь на решение, которое никто не наблюдал.

Everything else in this suite guards the *workitem*: the completion-guard hook
refuses `status: done` while `- [ ]` items remain. Nothing guards what happens
*outside* the workitem. That asymmetry is the expensive one — the crystal will
faithfully record a decision, carry it across three compactions, and hand it to
you intact, without ever asking whether the decision was ever true.

This gate is the missing step. It is a **protocol, not a hook** — see *Why this
isn't a hook* below.

### When it applies

Before any **irreversible external action**. The test is not the tool you use,
it is the effect:

> Could I undo this in the next minute, by myself, with nobody else affected?

If **no**, the gate applies. Typical categories — not an exhaustive list, and
the list is not the point, the test is:

- **publish / deploy** — pushing config or code to a live environment
- **delete / overwrite** — data, history, backups, branches (`push --force`)
- **send** — mail, messages, webhooks, notifications to real recipients
- **migrate** — schema changes, data transformations, backfills
- **external side effects** — any API call that charges, provisions, orders,
  grants access, or mutates third-party state
- anything touching **money, people, or someone else's system**

### The checklist

1. **Re-read `workitem.md`.** The file, not your memory of it. After a
   compaction your memory of it is a summary, and a summary is exactly where
   the `Basis` field goes missing.
2. **Name the Decision Log entries this action rests on.** Explicitly, by
   number. If you cannot name any — the action rests on nothing that was ever
   written down. Stop and write the entry first; the act of writing it is what
   surfaces the gap.
3. **Read the `Basis` of each one.** If **any** is `inferred` or `assumed` —
   **stop.** Do not proceed on an unobserved model.

### What "verify" means

Look at the **target system**. Not the config that configures it. Not the code
that writes to it. Not the documentation that describes it. Not a second
inference from a third artifact.

If a decision is `inferred` from a configuration file, the verification is to
observe the live behaviour or the actual stored state — because the thing
inference cannot tell you is **what else is going on that the config never
mentions**. A config says what one component was told to do. It is silent about
every other component writing to the same place, and about what was already
there before any of this existed. That silence is not evidence of absence, and
it is the exact shape of the hole this gate exists to catch.

Verification typically costs seconds. The action you are about to take does not
cost seconds to undo — that is the whole reason it is on this list. The
asymmetry is not close, and it is worth being boring about.

### When verification is impossible

Escalate to the user, and **name the hole explicitly** — do not soften it into
a generic "shall I proceed?", which invites a reflexive yes:

> Это действие опирается на DL #7 (`Basis: inferred` — выведено из
> `<источник>`, в `<целевой системе>` не проверялось). Действие необратимо:
> `<что именно произойдёт>`. Проверить не могу, потому что `<причина>`.
> Проверяем иначе, или принимаем риск явно?

If the user accepts the risk, that acceptance is itself a Decision Log entry
(`Source: user`, `Basis: user-stated`) — written **before** the action, not after.

### Why this isn't a hook

The rest of this suite prefers deterministic gates over soft guidance — the
completion-guard is a hook precisely because "does this file contain `- [ ]`" is
mechanically decidable. This gate is soft on purpose. The reason was **audited
rather than assumed**, and is written down so nobody "fixes" it later without
knowing what was measured.

**Interception is not the obstacle.** A `PreToolUse` hook receives the tool name
and the full tool input, the matcher is optional, and exiting `2` blocks the
call — every tool call is reachable. The only question is whether "irreversible"
can be told apart from everything else that arrives, and that splits three ways:

| How the action travels | Separable? | What it costs | Who could know |
|---|---|---|---|
| A named tool — an MCP tool, a publish / send / schedule tool | yes, by matcher | nothing | **not a plugin**: which tools exist is a property of the *installation*, not of the repository |
| `Bash` | only by parsing the command string | 75 lines of an admittedly approximate shell parser for **one** binary and two subcommands (measured on this suite's own `git-guard`), on top of a blocklist with no end | a plugin can, but the list is unbounded |
| Outside the tool boundary — a web console, a third-party UI, the user's own hands | never | — | nobody |

Under all three sits the limit that actually decides it: **a hook intercepts the
call, not the effect**, and "irreversible" is a property of the effect. `curl -X
POST` is a health check as often as it is a payment, and at the boundary the hook
stands on, the two are the same string.

So a general gate would fire on the wrong things and stay silent on the right
ones — and one that lies in both directions is worse than none, because it
teaches everyone to click through it. The enforcement here is the assistant
reading this and *doing it*: a weaker guarantee than a hook, stated plainly
rather than dressed up.

**Where a gate does work:** when the irreversible action has a stable name *and*
a stable syntax, the middle row collapses into the top one. `git commit` /
`git push` are exactly that, which is why `vdm-git:guard` exists and holds. Build
those one at a time, each named explicitly — do not build the general one.

### What to build instead, when the action is outside the harness

The bottom row of the table is not a shrug. It is the most common case in
projects where the assistant prepares work a human then applies — and there is a
known answer, confirmed in the field rather than reasoned out here.

Field report (`executor`, 2026-09-04, answering a question this suite had
left open since 2026-07-13). Four production publishes of a Google Tag Manager
container: the assistant built an import file with a script; a **person** opened
the vendor's web console, reviewed the preview diff and pressed Publish; the
assistant then verified against a fresh export. The assistant had no API access
at any point — so the irreversible action **is not in the tool trace at all**.
Not "it went through `Bash` and could have been caught": there is no event.

Three things carried the risk, and none of them is interception:

1. **A diff predictor.** The spec declares the expected shape of the change
   ahead of time — *N added / M modified / 0 deleted* — and the person compares
   it against what the vendor's preview shows **before** applying. A mismatch is
   a stop. This is a gate on the human's side of the boundary, made possible by
   handing them something to check against.
2. **An artifact that cannot do the damage.** An additions-only import
   physically cannot modify or delete anything. Safety by the construction of
   the file, not by permission to act on it.
3. **Verification after the fact, against a projection.** A tick in a document
   is a claim; a script that re-reads the live export and prints
   *confirmed / claimed-only / refuted* is evidence. Their two real incidents
   were both caught this way and would have been caught by no `PreToolUse`.

The generalisation, and the reason this belongs next to the gate discussion:
**when an action leaves the harness, strengthen the checkability of the artifact
the human carries out, and the reconciliation afterwards — not the prohibition.**
A prohibition you cannot enforce costs the same as none; an artifact whose
expected effect is stated in advance turns the person into the gate.

## Storage layout (DL #2, #18, #20, #12 in crystal-multi-root)

- **Roots** resolve through `resolve_crystal_roots()` in
  `${CLAUDE_PLUGIN_ROOT}/lib/crystal-path.sh`, in priority order:
  1. `crystal.paths` (array of globs) — explicit override.
  2. `crystal.path` (string, legacy single root) — back-compat.
  3. **Auto-scan** — any `tasks/` directory under project root, excluding
     hidden segments (`.git/`, `.stversions/`, `.obsidian/`, etc.) and
     common dependency dirs (`node_modules/`, `vendor/`). This is the
     default and works for classic single-root setups (finds `docs/tasks/`)
     AND monorepo / vault layouts (finds `packages/*/tasks/`, etc.).
- **Folder-style** (canonical, DL #12 in crystal-multi-root):
  `<root>/<slug>/workitem.md` plus optional `<root>/<slug>/references/`,
  `<root>/<slug>/attachments/`, etc. **This is the only layout we
  recommend for new workitems.**
- **Flat-style** (legacy): `<root>/<slug>.md` — recognized for back-compat
  with pre-suite single-file notes; the gate still applies. Don't create
  new flat workitems — promote to folder-style during onboarding.
- **Leaf is `tasks/`** (DL #1 in crystal-multi-root) — not configurable.
  Projects using `tickets/`, `issues/`, `workitems/` are out of scope.

### `references/` — the provenance rule («чат не хранилище»)

**A Decision Log entry has to stay re-checkable by someone who wasn't there, and
whatever makes it re-checkable is put in place *before* the entry is written** —
not afterwards, and not "if it turns out to matter."

Chat scrollback is not that. It is truncated by compaction, and pasted images are
typically the first thing to go — so the artifact a decision rests on evaporates
while the decision itself survives, leaving an entry that claims `Basis: observed`
with nothing left to show for it. An observation whose evidence is gone has
quietly decayed into an assertion, and nobody gets told.

There are exactly **two** ways to discharge that obligation, and every entry uses
one of them:

| | When | What it means |
|---|---|---|
| **Store** | the claim does not survive being retold | copy the artifact to `<root>/<slug>/references/<name>.<ext>` the moment it arrives; `Basis-detail` points at it |
| **Transcribe** | prose reconstructs the claim in full | the reconstruction goes into the entry itself; `Basis-detail` says where the original lives and why it was not copied |

Screenshots, raw API responses, log excerpts, query output, "I saw X" where X does
not survive retelling — those are the *store* column. Directory structures, config
values, lists, counts, schemas — prose carries them without loss, and the
transcription **is** the artifact.

#### Storing is one of the two answers, not the default

The rule as first shipped had only the *store* column, and so quietly assumed two
things: that the artifact is **yours**, and that keeping it is **worth
something**. Both break, often together.

1. **May you keep it?** Someone else's operational data — live identifiers,
   credentials, customer records, an export from another team's system — does not
   become yours because a decision leaned on it. In a repository that is published
   or distributed, the copy is **irreversible**: history keeps the file long after
   the file is deleted. This is a **veto**, not a discount — it removes the *store*
   column, so *transcribe* becomes mandatory and has to stand on its own.
2. **Is keeping it worth anything?** If your own prose already lets a reader
   re-derive the claim, the original adds weight and nothing else.
3. **Anchoring.** Vendoring a domain-specific specimen into the design crystal of
   a *general* tool drags the design toward that domain. Named separately from (2)
   because `references/` is the path of least resistance by which a domain crawls
   back in after being evicted from the prose — through the back door, while the
   rule is being obeyed to the letter.

**The veto reaches the retelling too.** In a published or distributed repository,
a name, a login, a ticket key or a work address written into the entry is
published exactly like the stored file, and history keeps it just as long. So
the transcription carries the claim without the identifiers: people by role ("the
reviewer", "a colleague on the payments team") or by an obviously fictional name,
other agents by role, keys and addresses as placeholders (`PROJ-123`,
`example.com`). The `Basis-detail` address of the original stays — it points
outside the repository, where the data is allowed to live. Field case
(2026-10-02): a published plugin repository carried 20 real people, 15 work
ticket keys and 22 agent names. Six of its seven stored copies were made after
this veto existed, and the prose, test fixtures and code comments — which the
veto as first written did not reach at all — carried the rest.

**Провенанс — не хоардинг.** The artifact is stored when the claim cannot be
checked against your own writing — *and* when you are entitled to store it.

#### An unexplained empty `references/` reads as forgetting

*Deliberately not copied* and *never got round to it* look identical from the
outside. So when the *transcribe* column is used, `Basis-detail` carries the
address of what was **not** copied — repository, path, date of observation, how it
reproduces — plus one clause on why. Without that line, "нельзя" and "не нужно"
become an excuse nobody can check, and the rule is back where it started.

This is what makes `Basis: observed` verifiable by someone other than the person
who wrote it. Without one of the two columns, `observed` is just a
stronger-sounding word.

### Cross-referencing workitems (wikilink form)

After folder-migration all workitems share basename `workitem.md`. Bare
`[[<slug>]]` wikilinks don't resolve under Obsidian's shortest-path matcher
(multiple `workitem.md` candidates → resolver gives up). Use disambig form:

```
[[<slug>/workitem|<slug>]]
```

Applies to:
- body wikilinks within other workitems / references / vault notes
- frontmatter `relates-to:` arrays
- `reference-for:` pointers in `<slug>/references/<name>.md` files

Examples:
- `[[orders-pipeline/workitem|orders-pipeline]]`
- `[[pdf-archive-pipeline/workitem|pdf-archive-pipeline]]`
- `[[recipe-tag-taxonomy/workitem|recipe-tag-taxonomy]]`

In multi-root mode the qualified form (see *Multi-root slug naming* below)
composes naturally: `[[packages-auth/auth-refactor/workitem|auth-refactor]]`.

### Multi-root slug naming (DL #6 in crystal-multi-root)

When multiple roots resolve, slugs are qualified with the path segment
immediately above `tasks/` to prevent collisions across roots:

| Single-root           | Multi-root                          |
|-----------------------|-------------------------------------|
| `auth-refactor`       | `packages-auth/auth-refactor`       |
| `billing-rewrite`     | `apps-billing/billing-rewrite`      |

The qualifier comes from `basename(dirname(<root>))`. In commands that
accept a slug (`crystal-cut <slug>`, `crystal-cave <slug>`), pass the
qualified form when multi-root is active.

On first `crystal-grow` in a project without the root, create it silently
(`mkdir -p` — no confirmation prompt, per DL #20). When `paths` is set
explicitly, create only roots that match the glob.

## Slug collision policy (DL #24)

Before creating, check both layouts:

1. `<root>/<slug>/` exists → refuse: "Crystal `<slug>` already exists at
   `<path>`. Use a different slug or open the existing one with
   `/vdm:crystal-cave`."
2. `<root>/<slug>.md` exists (flat file) → refuse with hint:

   ```
   × Collision: <root>/<slug>.md уже существует (flat файл).
     Crystal требует folder structure. Варианты:
       - Использовать другой slug
       - Вручную переименовать flat файл, затем повторить grow
       - (v2) Auto-convert flat → folder — отложено
   ```

3. Neither → proceed with creation.

## Migrating legacy docs (onboarding)

Installing the suite into a repo that already has a pile of old PRDs / task
notes is the most common first-run scenario. **`crystal-grow` is not the
migration tool** — it refuses on collision by design (DL #24). Migration is a
manual, judgment-driven move you do once per legacy file, not a command.

Pick one of three paths per file:

| Path             | When                                                          | How |
|------------------|---------------------------------------------------------------|-----|
| **move-to-references** | The doc is finished/historical but its content is worth keeping verbatim (specs, hand-offs, prior reasoning). | `git mv <root>/<slug>.md <root>/<slug>/references/<original>.md`, then hand-write a fresh `workitem.md` on top that summarizes and `[[links]]` the reference. Mirrors how this suite's own design crystal keeps `references/original-spec.md`. |
| **inline-rewrite** | The doc *is* the workitem, just in a pre-crystal format. | Create `<root>/<slug>/`, write `workitem.md` adapting the old content into the schema (frontmatter + `## Next actions` + `## Sidetracks`). Carry every open `- [ ]` across unchanged. `git rm` the flat original once content is transferred. |
| **delete**         | Stale / obsolete / superseded. | Just remove it. Not every old doc earns a migration. |

Two pitfalls when choosing the path:

- **Don't carry doc-type filenames into slugs.** If the legacy filename is a
  doc-type tag (`PRD.md`, `TODO.md`, `SPEC.md`, `NOTES.md`), it carries no
  content signal — rename to a descriptive content slug based on what the
  work *does*, per the project's domain. Example: `manual-pipeline/PRD.md` →
  `pdf-archive-pipeline/workitem.md`, not `PRD/workitem.md`. Slug stays
  kebab-case lowercase regardless (so `PRD` would double-violate: caps *and*
  meaningless).
- **Brainstorm transcripts → `references/`, not sibling workitems.**
  Brainstorm transcripts, design-discussion transcripts, and historical
  decision-log artifacts often *look* like workitems by structure (they may
  even contain a `## Decision Log`) but they're frozen content with no
  future obligations. Workitem = unit with future actions. Reference =
  frozen content, no own future. Default to **move-to-references** under
  the parent workitem (`<parent>/references/<name>.md`), not
  **inline-rewrite** as a sibling — unless the doc genuinely defines
  ongoing work.

Two rules that bite during migration:

- **Dates reflect real history, not the import moment** (the agent's P4). Set
  `created:` to the doc's first commit date and `last-updated:` to its last
  real touch. Don't hand-run the git plumbing — call the shared helper, which
  derives both in one shot and **falls back to filesystem birthtime/mtime in
  non-git projects** (crystal-migrate Sidetrack #3 — projects without git must
  still get honest dates):

  ```
  "${CLAUDE_PLUGIN_ROOT}/scripts/crystal-dates.sh" <file>   # → "<created>\t<last-updated>"
  ```

  (Under the hood: `git log --diff-filter=A --format=%as -- <file>` for created,
  `git log -1 --format=%as -- <file>` for last-updated, then `stat` birthtime/mtime
  when git can't answer.) The cave's recency view is only honest if it shows when
  work actually happened, not when you ran the migration. `/vdm:crystal-migrate`
  is the batch counterpart for a whole tree of legacy docs at once.
- **Importing an already-complete doc means writing it at `status: done` —
  which must contain zero `- [ ]`.** The completion-guard fires on the
  *creating* Write too (see `crystal-cut` → Gate behavior). Convert any
  leftover unchecked boxes to `[x]` or one of the five resolution states
  *before* the Write, or the gate blocks the import.

## Behavioral protocol

When `/vdm:crystal-grow [slug]` is invoked (or auto-promotion is accepted):

### Step 1: Classify session

If `session-type` isn't supplied, infer from the conversation so far. Use
the assistant's best judgment from the first few messages; default to
`other` when unclear.

### Step 2: Resolve root and check collisions

Run `resolve_crystal_roots`. The behavior depends on how many roots resolve:

**One root** (single-root mode, classic): use that root, run the collision
check below, proceed.

**Multiple roots** (multi-root mode, monorepo/vault): select target by CWD
confidence, fall back to HITL when ambiguous (DL #7 in crystal-multi-root):

| CWD signal                                                  | Confidence | Action |
|-------------------------------------------------------------|------------|--------|
| `pwd` is under exactly one resolved root                    | high       | grow into that root silently |
| `pwd` is the parent of exactly one `<x>/tasks/`             | high       | grow into `<x>/tasks/` silently |
| `pwd` is project root with ≥2 roots resolved                | low        | HITL — ask which root: «Куда заводим? <r1>/<r2>/<r3>?» |
| `pwd` is outside all resolved roots                         | low        | HITL — same question, with resolved roots listed |
| `slug` argument already contains `<root-qualifier>/` prefix | high       | use that root, slug = portion after `/` |

Then run the collision check below in the selected root. Abort with the
appropriate message on conflict.

### Step 3: Create the workitem

Read the template at `${CLAUDE_PLUGIN_ROOT}/templates/workitem-template.md`,
substitute placeholders, write to `<root>/<slug>/workitem.md`. Frontmatter:

```yaml
---
title: "<human title>"
slug: <kebab>
description: "<one-liner for cave/base overview>"  # optional
status: in-progress
session-type: <type>
created: <YYYY-MM-DD>
last-updated: <YYYY-MM-DD>
---
```

**The slug names the task, not the current step.** Ask: what closes this
crystal? If the answer is wider than the slug, choose the wider name before the
file exists — a rename later moves a folder that other files already link to.
Field report (2026-10-21): a crystal named after moving one service to a new
deployment, while the work was the vulnerability that move was one step of; the
user corrected it.

#### The canonical skeleton — reproduced here so one read is enough

The template remains authoritative. This copy exists because reading this skill
and *still* not knowing the shape of the file is a documented failure mode: an
agent that has to open a second file often doesn't, and then reconstructs the
shape from whatever is lying next to it. The two are kept from drifting by a
test (`tests/crystal-lint.test.sh` → "SKILL.md ↔ template agreement") that
derives the canon from the template and asserts every item appears here.

Print the live canon any time:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/crystal-lint.sh" --print-canon
```

Required H2 sections, in order:

```markdown
## Назначение        — goal, constraint, success criterion; incoming context
## Текущая модель    — what we believe RIGHT NOW; the only section rewritten in place
## Decision Log      — append-only; keep for brainstorm | prd-prep (DL #13), else may be dropped
## Sidetracks        — numbered `### #N. <title>` cards, `**Status:** open`
## Next actions      — the blocking tail; unchecked `- [ ]` here block crystal-cut
## References        — `references/` provenance + external links
```

`## Текущая модель` opens with where to start, in this one form, which the
session-start hook reads:

```markdown
**С чего браться (YYYY-MM-DD):**

1. <the first step, doable now>
2. <the next one; three at most>
```

The start of every session prints step 1, so a session that sees only that line and
this file begins where the last one meant it to. **Rewrite the block, date included,
after every decision that changes the order of the steps**, in the same edit as the
Decision Log entry. When everything left waits for an event, step 1 is the check of
it, not the step behind it: «проверить, пришло ли X: `<command>`». The block is
optional and `crystal-lint` never asks for it: without one the start shows the first
open Next action that has no `when:`, marked `▷` instead of `▶`. A `▷` on a crystal
that has a block means the block is not in this form. With `vdm-git`, a commit that
brings a decision or closes a step and leaves the block untouched gets a warning from
`git-guard-prepare`; when the order did not change, a new date in the block answers it.

Every Decision Log entry, verbatim shape:

```markdown
### #N / YYYY-MM-DD / <short title>

**Source:** user | assistant | both
**Basis:** observed | user-stated | inferred | assumed
**Basis-detail:** what was actually seen, or what this was derived from. If
`inferred` / `assumed` — say explicitly what was NOT checked.
**Context:** what was the question or option set
**Why:** rationale — including what was rejected and why
**Implication:** how this shapes the work going forward
```

`**Cross:**`, `**Supersedes:**` and `**Superseded-by:**` are optional.

`Basis:` is the field that earns the format. Prose never asks "and how do you
know?", so a conclusion resting on something you never checked reads exactly
like one you verified. Field report: an agent concluded "the filenames are
lying" — and only `Basis-detail` forced the admission that the files themselves
were never opened, just their names and hashes compared. Drop the format and
that is the first thing lost.

**Canon is a floor, not a ceiling.** Those sections and keys are the minimum. A
host repository may require additional frontmatter keys (`type:`, `relates-to:`,
…) and a workitem may add any extra section it needs — neither is a violation,
and `crystal-lint` reports only what is *missing*. A project convention and this
template are therefore never in competition; satisfy both.

#### Never infer the shape from a neighbouring file

Do not derive frontmatter or section structure by looking at another workitem in
the same directory, however canonical it appears. Nearest-neighbour is a cheap
and usually correct heuristic; here it is systematically wrong, and nothing in
the neighbour announces it. Two populations look identical to it:

- files imported by `/vdm:crystal-migrate` from a pre-crystal era (they carry
  `crystal-schema: legacy` when the import stamped them, and nothing at all when
  it didn't);
- files written under an *older* canon — the canon evolves, and a workitem from
  six months ago is not wrong, merely earlier.

The only sources of truth are this skill and the template. If you already read a
neighbour, that does not make it evidence.

Validate before handing off — the same check the `PostToolUse` hook runs:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/crystal-lint.sh" <root>/<slug>/workitem.md
```

### Step 4: Seed from shadow

Any sidetracks the assistant has been carrying in shadow mode go into
`## Sidetracks` as numbered `### #N. ...` entries with `Status: open` and
their `Возникло в:` provenance (Decision Log #5).

If promoting from shadow, the optional `description:` field is derived
from the shadow's tracked session intent (the one-line characterization
the assistant used to classify session-type). For explicit grow with a
slug argument, derive from the immediate invocation context or leave
commented in the template — the field is optional, blank is fine, but
filling it materially improves the cave/base overview signal-to-noise
when the workitem accumulates siblings. Keep it ≤80 chars, describe
what the work *does*, not what it *is* (verb-leaning, not noun-leaning).

### Step 5: Populate Tasks (TaskCreate)

For each unchecked item in `## Next actions` and each open sidetrack,
call `TaskCreate` so the user sees the workitem mirrored as ephemeral
visualization (Decision Log #21). The file remains source of truth — UI
ticks do **not** propagate back. Make this contract explicit when handing
off:

> ✓ Crystal `<slug>` создан. N задач помещены в Tasks как visualization;
> для resolve правьте `<root>/<slug>/workitem.md` (file = source of truth).

### Step 6: Announce

One-line confirmation with the path so the user can open it immediately:

> 🌱 Crystal `<slug>` создан: `<root>/<slug>/workitem.md`.

## Session resume

When a session starts, the SessionStart hook
(`${CLAUDE_PLUGIN_ROOT}/scripts/crystal-hydrate.sh`) lists active workitems and the
first step of each (`▶` the crystal's own «С чего браться», `▷` its first open item).
On invocation, Read the listed workitem(s) before continuing if relevant to
this session. If the SessionStart hook didn't fire (disabled / replaced /
older harness), do the same Read step manually as a fallback (Decision
Log #23, Layer 2).

After context compaction: if an active crystal was in scope before the
compaction summary, re-Read its workitem.md before continuing.

## Configuration sub-commands

`/vdm:crystal-grow [subcommand]` recognizes these as the first word of
arguments. When no subcommand matches, behave as the regular grow skill
described above. Full surface in v1 (DL #11 in crystal-multi-root).

### Enable / disable / reset

| Subcommand            | Effect on `.claude/vdm-plugins.json` → `crystal` |
|-----------------------|--------------------------------------------------|
| `off` / `disable`     | Set `enabled = false` (hooks stay silent)        |
| `on` / `enable`       | Set `enabled = true`                             |
| `reset`               | Remove the `crystal` key (revert to defaults)    |
| `config` / `status`   | Diagnostic: resolved roots + derived singleton + per-tier counts + non-canonical drift |

### Root paths (multi-root, DL #11)

| Subcommand                    | Effect                                              |
|-------------------------------|-----------------------------------------------------|
| `paths add <glob>`            | Append glob to `paths`; idempotent; warns if glob matches 0 dirs but still writes |
| `paths remove <glob>`         | Remove glob; warns if not found; empties → key deleted (falls back to `path` or auto-scan) |
| `paths list`                  | Pretty-print current `paths` + resolved roots; empty → "auto-scan active" |
| `paths set <g1> <g2> ...`     | Replace entire array (space-separated, supports quoted multi-word globs) |
| `paths clear`                 | Remove the `paths` key                              |
| `path <value>`                | Legacy single-root; **refuses** if `paths` is set (force `paths clear` first or edit JSON manually) |
| `path clear`                  | Remove the `path` key (migration helper)            |

### Status aliases (project-specific vocabulary mapped to canonical, DL #10)

| Subcommand                    | Effect                                              |
|-------------------------------|-----------------------------------------------------|
| `status-alias add <from>=<to>`| Map `<from>` → `<to>`; validates `<to>` against canonical taxonomy, errors on unknown |
| `status-alias remove <from>`  | Unmap; warns if not found                           |
| `status-alias list`           | Pretty-print current aliases; empty → "no aliases configured" |
| `status-alias clear`          | Remove the `status-aliases` key                     |

### Singleton invariant override

| Subcommand               | Effect                                                      |
|--------------------------|-------------------------------------------------------------|
| `singleton global`       | Exactly 1 active workitem repo-wide                         |
| `singleton per-root`     | Exactly 1 active per resolved root                          |
| `singleton off`          | No invariant; explicit user override                        |
| `singleton auto`         | Remove key → derive from #roots (1 → global, ≥2 → per-root) |

### Mixed-config policy

Setting `path` while `paths` is already set is refused with an explicit
error rather than written-and-warned (footgun avoidance). Same in reverse:
`paths` overrides `path` and emits a warning at SessionStart hook time.
To migrate from singular to plural: `path clear` then `paths add <glob>`.

### Defaults

When the `crystal` section is absent entirely: `enabled: true`. Everything
else flows from defaults:
- Roots: auto-scan from project root.
- Singleton: derived from #roots (global if 1, per-root if ≥2).
- Status-aliases: none.

This means a fresh install with no config works correctly for both classic
single-root (`docs/tasks/`) and monorepo/vault (`packages/*/tasks/`)
layouts with zero ceremony.

### Implementation rules (patching)

1. Read the file (if missing, start with `{}`).
2. Modify only the `crystal` key — preserve `learn`, `docs-sync`,
   `changelog`, `git-guard` verbatim.
3. For `reset`, delete the `crystal` key (do not leave `"crystal": {}`).
4. Use the Edit/Write tool — **do not** invoke `jq`; users may not have it.
5. Final file must be valid JSON, 2-space indent, trailing newline.
6. Validate `status-alias add`'s `<to>` value against the canonical
   taxonomy (`crystal_canonical_statuses` in `lib/crystal-path.sh`).

The same `crystal` config section is shared by all four crystal-* skills
and by the hook scripts (completion-guard, stop-reminder, hydrate). One
section, one source of truth.

### Config file path detection

1. `project_root` = `git rev-parse --show-toplevel` (fallback: `pwd`)
2. If `<project_root>/.claude/` exists → `<project_root>/.claude/vdm-plugins.json`
3. Else if `<project_root>/.qwen/` exists → `<project_root>/.qwen/vdm-plugins.json`
4. Else create `<project_root>/.claude/` and write there.

## Examples

### Example 1: Promotion from shadow

User: "Слушай, мы уже час крутимся вокруг auth refactor, и я вижу что у тебя
накопились побеги. Давай заведём crystal."

Assistant flow:
1. Classify session as `research` (already past threshold — 4+ tool calls).
2. Resolve root → `docs/tasks/`. Check collisions for slug `auth-refactor` — none.
3. Write `docs/tasks/auth-refactor/workitem.md` from template with the 3
   shadow sidetracks already captured.
4. TaskCreate for each: 2 open sidetracks + the 1 unchecked "Next action."
5. Announce: `🌱 Crystal auth-refactor создан: docs/tasks/auth-refactor/workitem.md.`

### Example 2: Direct grow with explicit slug

User: `/vdm:crystal-grow stripe-webhook-rewrite`

Assistant flow:
1. session-type inference from the conversation so far.
2. Check `docs/tasks/stripe-webhook-rewrite/` — does not exist.
3. Write the workitem with empty `## Sidetracks`, seeded `## Next actions`
   from the user's stated goal.
4. TaskCreate as in Example 1.

### Example 3: Configurable path

User: `/vdm:crystal-grow path tasks`

Assistant updates `.claude/vdm-plugins.json`:

```json
{
  "crystal": {
    "path": "tasks"
  }
}
```

Future `crystal-grow / -bud / -cut / -cave` and all hook scripts resolve to
`<project_root>/tasks/` instead of the default `docs/tasks/`.

## Quality gates

A grow has **two modes**, and they end in different states. Picking the wrong
one is not cosmetic: it either wastes the singleton slot or hides real work.

**Mode A — grow for an active session.** Work starts now.

- [ ] `<root>/<slug>/workitem.md` exists with valid frontmatter
- [ ] `status: in-progress`
- [ ] Singleton invariant respected: any other in-progress workitems were
      explicitly switched to `dormant` first (DL #11)
- [ ] TaskCreate has populated Tasks UI from the workitem's unchecked items
- [ ] User received the one-line confirmation with the path

`/vdm:wrap --clear` is the one exception to the singleton line above: it grows at
`in-progress` beside whatever is active, parks nothing and skips TaskCreate, since
the session is ending. A crystal nobody sees at the next start is the loss that key
exists to prevent, and the singleton warning is the accepted price (`wrap-skill` DL #17).

**Mode B — grow as parking.** A backlog item gets a home; nobody is working on
it, and nobody will today.

- [ ] `<root>/<slug>/workitem.md` exists with valid frontmatter
- [ ] `status:` is from the **pre-work tier** — `idea` | `draft` | `ready`
- [ ] Singleton **untouched**: an active workitem elsewhere keeps its slot, and
      this one does not claim it
- [ ] No TaskCreate — there is nothing in flight to visualize
- [ ] User received the one-line confirmation with the path

The distinction is the taxonomy doing its job, not an exception to it: the
singleton invariant was placed on the *active* tier precisely so that pre-work
items can accumulate without competing (DL #10 in `crystal-multi-root`). Parking
in `ready` is the taxonomy used as designed.

A crystal parked with a date to come back gets `deferred-until: YYYY-MM-DD` in its
frontmatter. Before the date it says nothing. From that date the session start
names it, and `/vdm:crystal-cave` prints the same, until the date or the status
changes. It holds in any status not in work (`idea`, `draft`, `ready`, `blocked`,
`dormant`); an active or a terminal crystal ignores it. A value that is not a date
is named: it reads as an alarm and rings nothing. A promise inside a crystal keeps
its own `(due:)`; this is for coming back to the crystal itself, which may have no
dated item at all.

Both modes owe the canonical shape. Mode B is where it is most often skipped —
parking feels like a note — and a parked workitem is exactly the one that will
be read cold, months later, by someone who was not there.

- [ ] `crystal-lint.sh <root>/<slug>/workitem.md` is silent, in either mode

## Integration with other skills

| Other skill        | Interaction                                                        |
|--------------------|--------------------------------------------------------------------|
| `crystal-bud`      | Append sidetracks to this workitem (or routed dormant)             |
| `crystal-cut`      | Close this workitem when all `- [ ]` are addressed                 |
| `crystal-cave`     | View this workitem + sidetracks + decision log                     |
| `/vdm:docs-sync`   | Phase 0 sweep surfaces this workitem if open                       |
| `/vdm:changelog`   | Soft-hinted by `crystal-cut` after a successful close              |
| `/vdm:learn`       | Soft-hinted by `crystal-cut` when sidetracks were resolved         |

## Reflexive case

This suite's own design document was promoted to a full crystal mid-brainstorm
(Decision Log #17) and is the first crystal that ever existed. It lives
**upstream, not in your project** —
`cc-vdm-plugins → docs/tasks/crystal-design/workitem.md` — because the plugin
ships only `plugins/vdm/`; its `docs/` tree is not part of the package. Read it
there for a worked example of the format and conventions; the structure
described in this skill is the structure that file follows.