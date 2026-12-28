---
name: wrap
description: "Before leaving a session for a clean one — /clear, closing the terminal, or choosing between a clean session and /compact: find what exists only in the chat, write each item where the next session will see it, prepare one commit, and name the phrase that starts the next session. Takes an optional next goal, or `--clear`: everything goes into a crystal or a note and no start phrase is handed over; or `--done`: the work of a focused session is over — may it be closed, whose each thing left is and what brings it back. Use when the user asks whether it is safe to move on or whether the work is finished — and on your own: `--done` in the turn a focused session's work ends, the check before YOU propose leaving into a new conversation: a restart after a plugin update (`vdx ai --restart`), `/clear` after a commit, a switch to another session. Triggers include: «можно в чистую сессию?», «можно переходить в чистую сессию», «тут что-то не переживёт?», «ничего не потеряется?», «в чате ничего не осталось?», «завершаю сессию», «можно закрывать?», «всё сделали или что-то осталось?», «новую сессию запускаю», «дай handoff», «через handoff», «идём в чистую сессию с …», «чистая сессия или compact?», clean session, wrap up, end the session, hand off, is anything lost?"
license: MIT
---

# wrap — leave for a clean session with nothing left in the chat

## Purpose

The chat is not storage. On `/clear`, everything that exists only in the chat is
gone: the user's words, the assistant's own recommendations, questions nobody
answered, promises with a date. What survives is files, git, the intercom store,
the project's memory, and crystals, which `crystal-hydrate` lists at session start.

This skill is the check the user asks for before leaving. It finds chat-only
items, gives each one a home the next session reads, commits once, and says how
to start. It adds no gate. Every item it writes becomes something an existing
mechanism already holds: a `- [ ]` the completion guard blocks on, a crystal the
start hook lists, a letter the intercom start line counts.

It is short by design. The user wants a verdict and a first phrase, not a report.

## Usage

```
/vdm:wrap                                # check only
/vdm:wrap механизм незаявленных групп    # check + the next goal
/vdm:wrap --clear                        # everything into files, no start phrase
/vdm:wrap --done                         # the work is over: may the session be closed
```

It also runs on the user's own phrasing (see the triggers in the description).
When the user names what comes next («идём в чистую сессию с X»), X is the
argument.

**Run it yourself before you propose leaving.** A restart after a plugin update
(vdx says «Hand the user the fix — `vdx ai --restart …`»), a `/clear` after a
commit, a move to another session: when the next conversation is a new one, the
chat dies just as it does when the user asks to leave. No phrase of the user's
triggers anything there, so the check is yours, and it comes before the
proposal, not after the user agrees. A restart that resumes the same
conversation (`--resume`) keeps the chat and needs no check.

**The last step went to a dated letter — the session is over.** After a turn that
leaves all the remaining work in letters `--at`, a focused session runs `--done`; any
other offers `/vdm:wrap` and says that this session can be closed. Never «меня разбудит письмо…»: the letter starts the project's
intercom session, not this one, and a session kept open for it waits for nothing.

## Protocol

### 1. Snapshot — one call

```bash
git status -sb; git stash list | head -3; "${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" check; "${CLAUDE_PLUGIN_ROOT}/scripts/list-open-crystals.sh" --waits
```

Read it for six things:

- **Changes that are not committed or not pushed.** Separate yours from those a
  parallel session or the user made. Name theirs and don't touch them.
- **Stashes.**
- **Pending letters.** Give the count only; the next session reads them.
- **Letters this session took and did not close** — the `✋` line that ends the output of
  `check`; absent when there are none. None may stay behind with its mark (step 3).
- **Active crystals.**
- **Waits with a day in the coming week and no letter ahead** (`⏳`; the block is absent
  when there are none). Those this session wrote or touched get their letter now
  (step 3); of the rest say nothing. `❔` means the store did not open: not checked,
  not «no letter».

### 2. Sweep the chat — eight classes

**The user's words first, from the transcript**, which keeps them whole after a
compaction:

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/owner-remarks.py"
```

It prints their sentences that no file written since the session began holds. Most are
questions and requests carried out; a remark made in passing is lost among them. Give
each line its home or «nothing to record». A trace is not a right record: the words may
stand in a closed item, or where nobody will look. `NOT CHECKED`: go through their
turns yourself.

**Then everything else**, yours included, from the start of the session or its last
compaction summary. Of each item ask: is it in a file the next session will read —
**with its date and its addressee**? Grep for a distinctive marker (a number, a name),
don't trust the memory of having written it. The subject being in a file is not the
item being there.

| Class | Example | Home |
|---|---|---|
| Decisions and the user's words | «две ветки, а мелочи — вручную» | the crystal's Decision Log, with the quote verbatim in `Basis-detail` |
| Your recommendations the next step depends on | "generalize both gates to every plugin" | the crystal: a Sidetrack card or `## Текущая модель` |
| Open questions, in both directions | one you asked that got no answer; one the user put off | Next actions `- [ ]`, naming who owes the answer |
| Promises and dates | «ждём ответа X до пятницы» | Next actions with `(due: YYYY-MM-DD)` |
| The user's own step, announced in the chat | «дай ссылку — я прочитаю внимательно», «посмотрю завтра», «отвечу им сам» | Next actions in the subject's home: `- [ ] <the user> — <what>, their words verbatim (due: …)`; a step with a date also goes to the user's list at the HQ (shared rule «The user's obligations go to HQ»). Work left unfinished where the user decides what is next («остальные пять разберём завтра») is their step too: under their name, never «we», with the day they return to it |
| Your promise bound to an event | «удалять начну, когда сойдутся все 30», «отвечу, когда придёт ответ», «смержу, когда CI позеленеет» | Next actions, on one item: `- [ ] <the step> — when: <the event>; check: <the command that tells>; letter: <slug>`. No session outlives the wait; the letter does (step 3, «A wait gets a letter for its time»). The start line of the next session prints every open `when:` item of an active crystal, with the time its letter checks it. A step that is hard to undo stays behind its check |
| Lessons and corrections | «не склеивать правку и отправку» | memory, or `/vdm:learn` when it is a rule |
| Facts obtained with effort | links, numbers, quotes found outside the repo | the crystal's `## Текущая модель` or References; `references/` under the provenance rule |

**Then look at where the crystal says to start.** Its «С чего браться» block and its
first open Next action without `when:` must still stand after this session's
decisions. A step the session dropped or did is fixed in the crystal, not in the
phrase (step 4): the next session begins with it.

If there is no crystal and nothing fits one, lessons go to memory and the rest
goes into an intercom note to self (step 4).

### 3. Write every item — don't ask whether to

Write every item yourself. Don't end the turn with "should I add X?". The user
is leaving and the answer never comes, so the question becomes one more thing
that dies with the chat. An extra line costs a line; a lost item is lost
entirely.

**A wait gets a letter for its time.** The item says what is owed; a letter to this
project itself is what comes back to it:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" send <this-repo> <slug> --at <YYYY-MM-DDTHH:MMZ> --body <file>
```

| The wait | The letter |
|---|---|
| Its time is known: a day, an hour, a scheduled run | for that time |
| No time, but a person was promised something on it: «если ночью сломается — напишу сразу», «отвечу, когда придёт ответ» | for the moment the result must already be there — the morning after the night, the day an answer is late. Silence is checked too: a job that never ran reports nothing |
| No time, and nobody was promised anything | none: the `when:` item alone. This one is unwatched, and say so |

The body stands without the chat: what was promised, to whom, in which words; the
command that tells; what to do when it broke and when it did not; the crystal and its
item. Convert the time with a tool. Then put `letter: <slug>` on the item, and one
letter may check several items. With no crystal the letter itself is the home. Another
project's letter about its own part is not yours: hands that check their job do not
keep your promise.

**A letter this session took goes back, with its reason.** The mark of `take` outlives
the session: the next one reads «taken by a session that is gone», no intercom session
takes it, and nothing says why it lies there. For every slug on the `✋` line:

| The letter | What you run |
|---|---|
| its work is done | `reply <slug> …`; nothing to answer — `pickup <slug>` |
| it waits for somebody or something | `release <slug> --note '<what it waits for, and the file where that is written>'`; for a step of the user's the note begins `for the user: ` |
| it waits for nothing, the work is just not finished | `release <slug>`: open again, any session takes it. Where the work stands goes to the crystal first |

The note is the reason, not the reminder: nothing raises a letter released with one. What
it waits for is an item of its own, with a date or a letter `--at`, as above.

Ask only what the files cannot hold without the user, and ask it before writing,
not after. Whatever the answer, it also needs a home, for example a `- [ ]`
saying the user decides.

Don't start new work during the check. Letters in the inbox, or a bug noticed on
the way, are recorded as items, not handled. Handling them is the next
session's job, and doing it here makes the answer long and the commit not the
last step.

### 4. Where the next goal lives

| Situation | Carrier | Start phrase |
|---|---|---|
| A crystal covers the goal | update its `## Текущая модель`, «С чего браться» first (below) | «продолжаем кристалл `<slug>`» |
| The goal takes several steps and has no crystal | `/vdm:crystal-grow` with `status: ready` (parking; the singleton stays free) | «берём `<slug>`» |
| Small, or a mix of loose ends | a note to self: `/vdm:intercom send <this-repo> <slug> --title '…'` | `/vdm:intercom pickup <slug>` |
| The user named nothing as next, and every step left is a dated item the start of a session reminds of | those items, asked of the disk (below) | none: one line says who reminds, and from what day |

**No phrase where the start reminds by itself.** Ask the disk, not your memory, for every
file that holds a step:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/list-open-crystals.sh" --surface <file> [<file>…]
```

`⏰` gives the day from which a start reminds: a week before the date, silent until then.
`👑`: the HQ session reminds, not the next ordinary one; name it instead. `⚠`: the item gets
a date or a letter `--at` (step 3), then ask again. The phrase stays, for that step, while
one is held by a crystal or a note, or is still `⚠` (an item in the HQ's or another
project's list always is: the phrase points at it), or the answer is `NOT CHECKED`.

**The crystal says where to start, and the session start prints it.** Before the
commit, in every crystal the session worked on:

- rewrite the block at the top of `## Текущая модель`: the line
  `**С чего браться (YYYY-MM-DD):**` with today's date, under it a numbered list, up
  to three steps in order (the form is in `/vdm:crystal-grow`). When the next step waits for an event, step 1
  is the check of it: «проверить, пришло ли X: `<command>`»;
  With `vdm-git`, `git-guard-prepare` warns when a commit brings a new decision, or
  closes a step of the block, and the block is as it was;
- make the first open Next action without `when:` a step that can begin at once;
- close the items this session's decisions dropped, each with its reason.

A note points to the crystal and does not retell it. Two retellings drift apart.
Every item the note does name carries the date and the addressee its home holds:
a note that drops a date its home has is a defect, not brevity.

**Order the note by the cost of missing, not by the session's routine.** First
comes an item due within two days, and anything going out to a person above the
user or to a customer. The routine — the daily sheet, commits, the inbox — comes
after. «Первым» is for such an item only: the next session reads it literally.

**A move bound to a time or an event carries its condition, not «first».** Write
«с утра 22.10», «после сбора 22.10», «к встрече 23.10 17:00 МСК» — the next
session may open four minutes later, on the same evening, and read «first» as
«now». When the user may come back before that time, add one line for now:
what to do now, or «сейчас — только то, что скажешь». `pickup` of a note to
yourself prints the local time beside it, so the receiving session can tell a
move that is due from one that is not yet.

Always name the slug. With several active crystals, «продолжаем кристалл» makes
the next session guess. The phrase ends there: no «сначала …», no step, no event to
check. A step written in two places drifts apart, and the user retypes the stale one;
what you want to add to the phrase goes into the block.

**The next session is focused: one line, and no phrase.** It is focused when the user
says so («в focused», «отдельной сессией на тему X»), or when you are about to hand them
`vdx ai … --focused` yourself. That *this* session is focused says nothing about the next.
The topic of a focused session is its first prompt, so a phrase beside the line would be a
second one.

1. Choose the topic once: a few words of the subject, never the task, which is in the
   carrier. For a crystal its slug is among them: «сверка счетов, кристалл `<slug>`» — the
   new session opens it, and «С чего браться» says the rest.
2. A note to self carries that topic, or the new session does not see it: add
   `--topic '<topic>'` to its `send`; one sent earlier without it gets it by
   `intercom.sh topic <this-repo>/<slug> '<topic>'`.
3. The line is the script's, not yours — the same argument, quoted there:

   ```bash
   "${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" open-line '<topic>'
   ```

   Hand it over as printed, without `--prompt`.

Only when a note cannot be given the topic (`topic` refuses: archived, or not yours) does
the answer say so: «записку `<slug>` новая сессия сама не увидит».

### 5. One commit, at the end

Finish all writes first, then prepare one commit:

- **With `vdm-git`:** run `git add <files>` and
  `git-guard-prepare '<subject>' -- <files>` (`command not found`: its full path is
  in the `[git-guard]` reminder), then hand off the printed line —
  or, where the project grants commit, read that it says `committed`.
- **Without it:** list the files and let the user commit them.

Memory and intercom notes live outside the repository and are not part of the
commit.

If anything was written after the line was printed, the line is stale. Prepare a
new one and say that the old one no longer works.

### 6. What dies with the session

These can't be saved; name them:

- background tasks and monitors;
- cron jobs scoped to this session;
- files in the session scratchpad.

The result of each one that matters still has to reach somebody: its home is a
`when:` item with its letter (steps 2 and 3), not a line of a note. If nothing is
running, say so in one line.

A wait nothing runs dies too: an event you promised to act on, with no monitor at
all. Naming it here does not save it, the same item and letter do. «Никто не следит»
is left for a wait with no time and no promise to a person behind it.

### 7. The answer

Answer in the user's language, short, in this shape:

```
<Можно | Можно после коммита | Пока нельзя: причина>.

Ближайшее у тебя: <1–3 твоих хода по сроку, каждый со сроком и адресатом | —>
Было только в чате → записал:
- <что> → <файл>
Оборвётся с сессией: <что | ничего>.
Ждёт события: <событие → шаг, файл; проверит письмо `<slug>`, <когда> | никто не следит: ни срока, ни обещания | —>
Не моё, не трогал: <файлы | —>.

<строка коммита, если есть>

Новая сессия: «<фраза со слагом>» | Фраза не нужна: дальше — <что, словами>, пункты с датой в `<файл>`; <старт сессии | HQ-сессия> напомнит <сегодня же | с ДД.ММ, до того молчит>
```

For a focused next session the last line is the one `open-line` printed, on a line of its
own, instead of the phrase. Never both:

```
Новая сессия:

vdx ai '<root>' --focused '<тема>'
```

**A promise to a person with no dated letter is not «Можно» yet.** Write the letter,
then the verdict. This holds for a promise of word on a failure above all: the hour it
is needed is the hour nobody is here.

If nothing was chat-only, say so in one line and give the last line, whichever it is.
Don't list everything that was already in files.

«Ближайшее у тебя» is the user's own moves, taken from the homes, nearest
deadline first — not the assistant's. The user sees before leaving what the next
session will start from, and can correct the order while it is still cheap.

With `--clear`, the answer is the one in that section, not this one.

After the user runs the commit, verify it with `git log -1 --stat` and answer in
one line.

## `--clear`: leave with nothing to carry

The user is done for today and will open the project some other time, perhaps
for other work. They must not receive anything the next session needs that
exists nowhere else, so this mode hands over **no start phrase at all**, not even
a bare one. A phrase is a copy the user has to keep. A crystal is listed at
session start without anyone keeping anything.

It runs only when the user names the key: `/vdm:wrap --clear`, `/vdm:wrap clear`,
or in words. It takes no next goal, because what comes next is the next session's
choice; a goal said beside the key is one more chat item to write down.

Steps 1, 2, 3, 5 and 6 run as above. This section replaces step 4 and the answer
of step 7.

**Find the home first; the session may not know it has one.** Work often falls
under a crystal the session never named. Run
`"${CLAUDE_PLUGIN_ROOT}/scripts/crystal-cave.sh"`, read the slugs and descriptions
of every status, and open `## Назначение` of any candidate before deciding that
nothing fits.

| What the project has | Home for the chat-only items |
|---|---|
| A crystal the session worked in | that crystal |
| A crystal the work belongs to, named or not, in any status but a terminal one | that crystal |
| Crystals, and none fits | a new one: `/vdm:crystal-grow` with `status: in-progress` |
| No crystals | a note to self: `/vdm:intercom send <this-repo> <slug> --title '…'`, which the start line counts |

Lessons still go to memory or `/vdm:learn`. Items of unrelated work go to the
crystals they belong to; one session can fill several.

**Make sure the home shows up by itself.** The start line lists active crystals;
it does not list a `ready` or `dormant` one unless a date calls it.

- A crystal not in work that received an open step goes to `status: in-progress`.
  Exception: work that should come back on a known date gets
  `deferred-until: YYYY-MM-DD` and keeps its status; the start line names it from
  that date.
- Leave the other active crystals as they are, even if that breaks the singleton.
  The warning is the accepted price of nothing going unseen.

**What would have been the phrase goes into the crystal.** The step to start from
is step 1 of the crystal's «С чего браться» (step 4), so «сначала проверить X» is
written there, not as a tail. Where things stand goes to `## Текущая модель`. A date is
`(due: …)` on the item and an event is `when: …; check: …; letter: <slug>`, with the
letter sent, as in steps 2 and 3. A note
to self needs no pickup phrase either: its title says what it is.

**The answer, and nothing else:**

```
<Можно: всё в кристалле `<slug>` — <о чём он>[; …] | Можно: в чате не было ничего, чего нет в файлах | Пока нельзя: <один вопрос>>.

<строка коммита, если есть что коммитить>
```

No «Новая сессия», no «Ближайшее у тебя», no list of what went where, no letter
count, no other session's files. «Можно» means two checks passed, since it is the only
thing the user leaves on: every item was found by grep for its marker (step 2), and
every promise to a person that waits for an event names a letter that is ahead — run
`"${CLAUDE_PLUGIN_ROOT}/scripts/list-open-crystals.sh" --waits` again after the writes,
and look at `letter:` on those without a day. The commit line
stays, because it holds nothing unique. The one extra line is a promise to a person
that a letter now keeps: «Обещание сказать о сбое ночью проверит письмо `<slug>`,
<когда>».

Name each home in words, what it is and what it is about, and give the slug as
its address: «Можно: всё в кристалле `wrap-skill` — история скила wrap», «…в
записке себе `<slug>` — <о чём>». The user reads the verdict with nothing open, so a
bare slug tells them neither that it is a crystal nor what it holds.

## `--done`: the work is over — may this session be closed

The user opened a focused session for one piece of work, and has to know when to close
it: is it finished, and will what is left come back by itself, to whom, with or without
them. That answer ends the turn in which the work ends. Nobody has to ask for it.

**When.** The work is done, or everything left waits for somebody or something outside
this session. Not while a question or a step of the user's is awaited *here*: ask it and
stop, the verdict comes after. Once per ending; if the user goes on with something small,
repeat the verdict only when it changed, in one line.

**Not here:** a session an agent started and the user has not joined, and an intercom
session. Their result goes to that agent by letter.

Steps 1, 2, 3, 5 and 6 run as above, with the homes of `--clear` in place of step 4 and
no start phrase. Then ask the disk, not your memory, what brings each thing back, for
every crystal that holds something this session leaves:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/list-open-crystals.sh" --surface <slug> [<slug>…]
```

| It prints | You may say |
|---|---|
| `✉` a letter ahead | it starts a session at that time |
| `⏰` a date | the start of a session names it once the date is past |
| `▶` the crystal is in work | the start of every session names the crystal |
| `👑` a live HQ session | waits and past dates go to that session, not to the next ordinary one: name it |
| `⚠` nothing | **not «it will come up»**. Give the item a `(due: …)` or a letter (step 3), run it again, then answer. An event with no date gets the day to look whether it happened |

A thing kept elsewhere needs a mechanism you can name just as well: the file and what
reads it. A letter to another agent brings back *their* work, not their answer: if this
project needs the answer, that is an item of its own.

**The answer** is the last thing in the reply, under what was done, in the user's language:

```
<Можно закрывать: <почему> | Можно закрывать после коммита | Пока нельзя: <причина>>.
- <что осталось, словами> — <чьё>; записано: <файл, пункт>; поднимет: <что и когда>; <решится без тебя | понадобишься ты: зачем>

<строка коммита, если есть>
```

One line per thing left, nothing else in the list: not what was done, not other sessions'
work. The check itself is not told, neither above the verdict nor in it: a letter you set
stands on its item's line, and a tool that failed is named only when it changes the
verdict. Say the verdict once. «Чьё» is one of three:

- **the user's**: the command ready to paste, or the question;
- **another agent's**: who, and the letter by its slug;
- **waits** for a time or an event: which.

Nothing left is one line: «Можно закрывать: всё сделано, ничего не осталось».

«Пока нельзя» stands when a thing has no home, or nothing raises it and you could not
change that: say «само не всплывёт» on its line. A verdict without the mechanism is worse
than none — a focused session said «закрывать можно, всё в разделе 3», and the user had to
ask who would start that work, when and why (field case, 2026-12-24).

When the user sends `--clear` after this verdict, run its check and answer with its one
line. When they ask in the same breath whether the rest will come up («всплывёт само?»),
the lines of this section stand under that answer.

## Clean session or compact?

- **Choose a clean session** when the next step stands on files (a crystal, a
  note) or is a different task. Compact keeps a retelling, and a retelling loses
  detail without saying so.
- **Choose compact** when the work is in the middle of one step, and its working
  state (intermediate measurements, what was just tried) costs more to write out
  than to retell.

Either way, run steps 2–3 first. Compact loses the same things as `/clear`, just
less visibly.

## Anti-patterns seen in the field

| Pattern | Cost |
|---|---|
| Ending the last turn with a question | the user leaves, and the answer and the item are both lost |
| Preparing the commit before the writes are finished | the user runs a line that misses files |
| A start phrase without a slug | the next session guesses among active crystals |
| A start phrase with a tail, «…: сначала разобрать X» | the first open item of the crystal was a step the same session had dropped, and the right one lived only in the phrase; the user: the crystal must surface by itself, and say by itself where to begin (2026-11-05) |
| The line `vdx ai … --focused` and, beside it, «первой фразой: `/vdm:intercom pickup <slug>`» | two first prompts for one session; the note already carried the topic and would have been counted at the start. The owner: «--focused — это и есть промпт, т.е. первая команда» (2026-11-06) |
| Leaving with a letter still marked as taken | a focused session took two letters, both waiting for the user, and was leaving; the count in step 1 did not tell them from the rest (2026-11-25). A month later four letters in the store of this machine carried the mark of a session that was gone, three of them a focused one's, with no reason beside it (2026-12-27) |
| Handling the inbox or doing found work during the check | a long answer, a second commit, and the check stops being short |
| Saying "everything is in files" from memory | an item you believed written wasn't there; grep for it instead |
| Committing what another session staged | their work lands in your commit |
| Taking «the subject is in a file» for «the user's step is recorded» | the user said «give me the link, I'll read it carefully» about a letter to the head of their company, due in 36 hours; the crystal held the subject, nothing held the step (field case, 2026-10-21) |
| Ordering the note by the session's routine | the same letter went last, as «three words on the text», under the daily sheet and the commits; the next session read «first» literally and the user had to ask why the most important item was not on their list |
| Proposing a restart into a new conversation without running the check | a plugin was updated, the assistant handed over `vdx ai --restart` and its own handoff «всё в workitem»; the promise «удалять начну, когда сойдутся все 30» had no condition anywhere, and the next session started with the owner asking where it was being watched (field case, 2026-10-23) |
| A promise bound to an event, written as a plain item | «22 open» at session start, the item that held an irreversible step indistinguishable from the rest; `when:` on the item is what the start line can show |
| «Никто не следит» about a promise to a person | an HQ session promised «если что-то сломается, напишу сразу» and left through `--clear` with a `when:` item; the hands' results came by letters nobody was there to read, and a failure on a Friday night would have reached the owner on Monday. The owner had to ask twice before a letter for the morning was set (field case, 2026-12-18) |
| «Меня разбудит письмо» | two focused sessions gave their last step to a letter `--at` and stayed open until the owner noticed: the letter starts another session (field case, 2026-12-18) |
| Retelling a crystal item without its date | «three words» instead of «a letter to the head of the company — by Friday»: the date and the addressee were in the crystal, the note lost both |
| Deciding the session has no crystal because it never named one | a second crystal grows beside the one that holds the history, or the items land in a note nothing links to it |
| Handing over a phrase after `--clear`, even a bare one «for convenience» | of 357 start phrases (2026-10-01…11-09) 194 carried a tail and 109 of those a step or an order; about one next session in three opened on something else; right after a wrap the user asked five times for no prompt at all (2026-11-03…05) |
| A phrase for steps the start of a session raises by itself | every next step was an item with a date; the user: «а можно без этого промпта? зачем он?» — it repeated the reminder and pushed them to open the subject before its day (2026-11-10) |
| A `--clear` verdict that names only a slug | «Можно: всё в `wrap-skill`» was the first run's whole answer; the user's next message asked what it meant (2026-11-10) |

## Integration

| Skill | Role here |
|---|---|
| `/vdm:crystal-bud` | a chat-only item that is a sidetrack |
| `/vdm:crystal-grow` | the next goal needs its own crystal (`status: ready`); with `--clear`, work no crystal covers (`status: in-progress`) |
| `crystal-cave.sh` | with `--clear` and `--done`, finding the crystal the work belongs to |
| `list-open-crystals.sh --surface` | with `--done`, what brings each open item back; in step 4, whether and when a start reminds of the dated items in a file |
| `/vdm:intercom` | the letters this session took, given back (`release --note`); the line that opens a focused session (`open-line`); the letter for a time that keeps a wait (`send --at`); the note to a future session of this repository; from an HQ session it is marked for the next HQ session (`session: hq`), which takes it |
| `/vdm:learn` | a lesson that is a rule, not a fact |
| `vdm-git:guard` | the single commit at the end |

Field source: Claude Code transcripts from 2026-09-03 to 2026-09-30, about 45 of
the user's "can we move to a clean session?" asks in 10 projects. The analysis
and decisions are in `cc-vdm-plugins → docs/tasks/wrap-skill/workitem.md`
(upstream, not in your project). The `--clear` numbers: 365 runs in 23 projects,
2026-10-01…11-09, `references/start-phrase-scan.py` beside that file.
