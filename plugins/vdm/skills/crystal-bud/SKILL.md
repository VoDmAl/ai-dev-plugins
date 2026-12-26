---
name: crystal-bud
description: "Append a sidetrack (побег) to an active or routed-dormant crystal. Use proactively whenever a session surfaces an observation, deferred follow-up, or implicit dependency that isn't the current main goal — capturing now prevents loss under context pressure. Triggers include: adjacent code observation (stale TODO, smell, comment drift), ecosystem block (dep X requires Y v8 incompatible with Z), 'we should also…' or 'later we'll need…' statements, implicit dep noticed while reading code, failed attempt with useful diagnosis, tooling bug worked around, raised/lowered threshold, dropped earlier-in-scope work. Continuous capture is the assistant's job; the user reviews periodically. Default = capture; false positives cost one line, missed побег costs the whole reason the crystal-* suite exists."
license: MIT
---

# crystal-bud - Capture a Sidetrack

## Purpose

Records a побег (sidetrack) into a crystal workitem's `## Sidetracks`
section. The assistant captures continuously (no `AskUserQuestion`
confirmation per побег — that creates UX friction and Decision Log #3
chooses hybrid capture: assistant writes, user revises later in
`/vdm:docs-sync` Phase 0 or by editing the file directly).

Capture early, capture cheap. The cost of a redundant sidetrack is one line
in the file; the cost of a missed sidetrack is the entire reason the
crystal-* suite exists.

## When to bud (proactive triggers)

Bud whenever the conversation surfaces any of:

- An observation about adjacent code/behavior that isn't the current goal.
- A "we should also..." or "later we'll need to..." statement.
- An implicit dependency the assistant noticed while reading code.
- A reject/defer decision worth remembering (often pairs with a Decision
  Log entry — see `crystal-cave` for the format).
- A failed attempt with a useful diagnosis that doesn't fit the current step.

If unsure whether to capture — capture. False positives are cheap; the user
can mark them `cancelled` during review.

**Before you say that everything is recorded**, run

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/owner-remarks.py"
```

It prints what the user said in this session that no file holds: a remark riding on an
answer to something else («that one we skip», «by the way…») is the one that gets
acted on and never written. Give each line its file or «nothing to record»;
`NOT CHECKED` means the claim has nothing under it. A trace is not a right record:
open the item and see that it says the whole of it and is still open.

## Sidetrack card format (DL #5)

Each sidetrack is a numbered heading in `## Sidetracks`:

```markdown
### #N. <short title>

**Возникло в:** <section name or inline anchor in this workitem>
**Описание:** <one or two sentences>

**Status:** open
```

The status line uses one of the six lifecycle states from Decision Log #9:

| State                          | Meaning                                                |
|--------------------------------|--------------------------------------------------------|
| `open`                         | Captured, awaiting decision                            |
| `resolved`                     | Done within this workitem                              |
| `migrated → <slug>`            | Moved to another workitem (cross-link required)        |
| `cancelled (reason: ...)`      | Explicitly dropped via HITL with rationale             |
| `deferred (deadline: YYYY-MM-DD)` | Postponed until a target date                       |
| `promoted-to-stem (→ <sibling>)`  | Promoted into a sibling crystal (workitem split)    |

The `crystal-cut` gate recognizes all six as "closed enough" — only `open`
blocks done-transition (the gate actually checks `- [ ]` checkboxes; see
the inline marker convention below).

## Inline marker + bi-link (DL #5)

When the побег surfaced inline in the workitem text, leave a marker at the
spot of origin and back-link from the sidetrack card:

In the body of the workitem, where the побег came up:

```markdown
- [ ] см. Sidetrack #N
```

This `- [ ]` is the checkbox the `crystal-cut` gate counts. Resolving the
побег means flipping `[ ]` → `[x]` AND updating the sidetrack card's
`**Status:**` line.

In the sidetrack card itself, the `Возникло в:` line points back to the
section where the marker lives. Together they form a footnote/endnote pair.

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

## Routing (DL #16)

**A remark goes where the next step will look for it**, not into the artefact being
written now. How to write to a group of people belongs in their profile or the rules of
such letters, not in the letter at hand; a fact about a person, in that person's file. A
crystal is the home of what is still to be done or decided.

When the repo has one active crystal — append there, done.

When the repo has dormant crystals (Decision Log #11: `1 active + N dormant`),
classify the побег by topic before appending:

1. Match the побег's topic against each dormant crystal's `title` and
   recent sidetracks. If a high-confidence match exists → append to that
   dormant crystal and note `Routed to: <slug>` in the card.
2. Low confidence → default to active. Safe default: don't lose anything.

Misroutes are fixable post-hoc with `/vdm:crystal-bud --to <slug>` or by
manually moving the card.

The card always includes the routing decision explicitly, so the user can
see where it landed and revert:

```markdown
**Routed to:** auth-refactor (auto, confidence high)
```

## Behavioral protocol

When `/vdm:crystal-bud [text]` is invoked (or proactively triggered):

### Step 1: Locate target crystal

Resolve the crystal roots via `${CLAUDE_PLUGIN_ROOT}/lib/crystal-path.sh`
(`resolve_crystal_roots` — may yield one or many in multi-root setups),
find workitems with `status: in-progress`. Singleton mode comes from
`derive_singleton_mode`:

- `global` (single-root or explicit): expect one active workitem; if
  several exist (violation), warn and pick by recency.
- `per-root` (multi-root): each root has its own active. Pick by CWD —
  if pwd is under one of the resolved roots, target that root's active.
  Outside all roots → ask which.
- `off`: no invariant; pick by recency unless `--to` overrides.

If `--to <slug>` was supplied, target that workitem directly. In
multi-root mode the slug should be qualified (`<root-qualifier>/<slug>`,
DL #6); if unqualified and unambiguous, use it. If no active crystal
exists in the chosen root, propose `crystal-grow` first.

### Step 2: Determine next sidetrack number

Read the target workitem's `## Sidetracks`, find the highest `### #N`
heading, use `N + 1`. If the section doesn't exist yet, create it and
start at `#1`.

### Step 3: Append the card

Write the sidetrack card to the end of `## Sidetracks` using the format
above. Set `**Status:** open`. Add `**Routed to:**` only when routing into
a dormant crystal (i.e. not the singleton active).

### Step 4: Place the inline marker (MANDATORY — DL #14 in crystal-multi-root)

**Every sidetrack with `Status: open` MUST have a corresponding inline
`- [ ]` marker somewhere in the workitem body.** Without it the
`crystal-cut` gate cannot see the obligation — the gate counts `- [ ]`
checkboxes, not `Status:` text. A sidetrack with `Status: open` and no
marker is invisible to discipline and will pass cut silently.

Placement rules:

| Origin of the побег                              | Where the marker goes                                    |
|--------------------------------------------------|----------------------------------------------------------|
| Inside the workitem's body (DL entry, Next-actions discussion, paragraph) | At the spot of origin: `- [ ] см. Sidetrack #N` |
| Outside the workitem (code observation, implicit from conversation) | Append to a `## Pending sidetracks` block inside `## Next actions` (or create the block if absent): `- [ ] см. Sidetrack #N — <one-line hint>` |

Resolving a sidetrack later means flipping its inline marker `[ ]` → `[x]`
**and** updating the sidetrack card's `**Status:**` line; the two must
stay in sync.

**Deterministic enforcement (shipped), at two moments:**

- **At the write** (vdm 2.36.0): the `crystal-lint` PostToolUse hook reports
  an open card the change left without its marker — measured against HEAD, or
  against the text before the edit when HEAD has no version of the file, so
  older orphans are not recited on every edit. Write the marker in the
  same edit as the card, or first: a card written a step ahead of its marker
  is reported in between. The number sits in the open item, the checkbox line or
  its wrapped continuation, one number per checkbox — "Sidetracks #1 и #2",
  "побег #N", an example in a fence or a closed `- [x]` item is not seen.
- **At `done`**: the orphan-sidetracks gate in `crystal-completion-guard.py`
  blocks the transition whenever any `Status: open` card lacks its inline
  marker. Implementation in `lib/crystal-path.sh` as
  `audit_sidetracks_without_markers <workitem-path>` (bash) and mirrored in
  the python guard. See `crystal-cut/SKILL.md` → "Orphan-sidetracks gate" for
  the gate diagnostic and fix path.

### Step 5: TaskCreate (DL #21)

Add a Task mirroring the new sidetrack as ephemeral visualization. Tasks
sync events for the crystal suite are: `crystal-grow` populates initial,
`crystal-bud` adds one, `crystal-cut` reconciles at close. File remains
source of truth — UI ticks don't write back.

### Step 6: Brief confirmation

One line, no fanfare:

> 🌿 Sidetrack #N → `<slug>`: <short title>

## Examples

### Example 1: Proactive capture mid-implementation

Assistant is implementing a feature, reads adjacent code, notices a stale
TODO. Without waiting for user prompt, bud:

> 🌿 Sidetrack #4 → auth-refactor: legacy TODO in `Token::refresh()` mentions a removed flag

Card written, Task added, work continues on the main thread. User reviews
in next `/vdm:docs-sync` Phase 0.

### Example 2: Explicit user invocation with routing

User: `/vdm:crystal-bud --to billing-rewrite пересмотреть rounding для multi-currency`

Card lands in `docs/tasks/billing-rewrite/workitem.md` (dormant) rather
than the active `auth-refactor`. `**Routed to:** billing-rewrite (explicit)`.

### Example 3: Auto-route to dormant by topic

User mentions a Stripe webhook issue while assistant is working on the
active `auth-refactor` crystal. Dormant `stripe-webhook-rewrite` exists.
Assistant routes there with confidence note:

> 🌿 Sidetrack #2 → stripe-webhook-rewrite (auto-routed): retry-after header parsing

## Quality gates

- [ ] Card has all four required lines (heading, Возникло в:, Описание:, Status:)
- [ ] **Inline `- [ ] см. Sidetrack #N` placed somewhere in the workitem body (MANDATORY for every `Status: open` card; DL #14 in crystal-multi-root)** — either at the spot of origin (when the побег surfaced in body text) or in a `## Pending sidetracks` block under `## Next actions` (when implicit/external)
- [ ] Routing decision explicit in `**Routed to:**` whenever non-default
- [ ] TaskCreate fired for the new sidetrack
- [ ] `last-updated:` frontmatter date bumped to today

## Configuration

Shares the `crystal` config section with the other three crystal-* skills.
See `/vdm:crystal-grow` for sub-commands. Disabling via `crystal off`
silences the auto-promotion proposal but does **not** suppress
`crystal-bud` — capture is the cheap operation; the gate is the expensive
one.
