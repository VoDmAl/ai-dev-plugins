---
name: pending
description: "Who owes what, to whom, and by when — a summary of open items across the files a project declares, grouped by owner, with overdue and due-this-week separated out. Use when the session starts with «что висит», before preparing a recurring meeting, when closing a session, or when an item needs an owner and a review date. Triggers include: «висяки», «что висит», «кто кому должен», «просрочено», «мяч у нас», pending items, open loops, who owes what, overdue."
license: MIT
---

# pending — open items that can actually fire

## Purpose

An open checkbox has no second artefact to compare it against, so "this went
stale" is not detectable at all: the list looks current right up until someone
reads it against the record by hand. Field measurement, one repository: a manual
sweep took a whole session and produced 288 open items across 39 tracks, **263
of them with no review date** and dozens with no owner.

The missing artefact is the **date the item promised to be revisited**, written
on the same line as the promise. With it the signal becomes an ordinary
comparison, and this tool is that comparison.

## The line

One line per obligation, in the full form — Dataview inline fields, so a vault
can query them:

```
- [ ] **<what>** — <details> [who:: <slug>] [state:: ask] [nudges:: 0] [track:: tracks/x] [due:: 2026-09-26]
```

- **`who::` — who moves now.** Until the other side confirms, that is us: a
  request becomes theirs only once they said yes. A profile slug from `people/`
  (it groups with a wikilink to the same profile), a name from `comms.owners`,
  or `we`. The person we wait on is named in the text.
- **`state::`** — `ask`: not sent yet; `sent`: gone out, we wait; `ack`: they
  confirmed, and `who::` is now them. Done is `[x]`, when the matter is done,
  not when it was handed over. `[-]`, Obsidian Tasks' "cancelled", closes the
  line too; `[/]` (in progress) and any other state keep it open. Whether a letter left is read from the letter's
  own file (`sent:`), not from this line.
- **`due::`** — the review date: the day we come back to it if nothing
  happened. It stays ours after the hand-off. **Last of the fields:** Obsidian
  Tasks reads Dataview fields only at the end of the line (Tasks 8.2.0, a vault
  checked it, 2026-10-24), so after `due::` come only Tasks' own —
  `completion::`, `cancelled::`. This tool reads the fields in any order.
  Dataview's round brackets, `(due:: 2026-09-26)`, are the same field.
- **`nudges::`** — how many times we reminded; the report shows it from 1 up.
- **`track::`** — where the matter lives, when the line is not in that track's
  own file (a central ledger).
- **`at::` / `plan::` — the knot**, when the line has one: a date that is not
  ours to move — a meeting, an event, the other side's date. `due::` stays the
  review date, and moving it never moves the knot. `at::` is the knot itself;
  `plan::` names a plan item there (`#<id>`), and closing this line is its deed.
  Write it as the date or as the meeting it is — `[at:: 2026-11-20]`,
  `[at:: meetings/2026-11-20-sync]`, `[plan:: meetings/2026-11-20-sync#a3f]` —
  before `due::`. The date is read from the start of the value, or else from the
  name of the last folder in the path before `#`; `meetings/2026-11-20-sync/agenda.md`
  counts, its last name being a file in that folder. The meeting's file is not
  opened. A knot does not make a line an item by itself: a section or `who::`
  does.
  **When the knot is the other side's deadline, `due::` leaves reserve before
  it**: count the chain back from the knot and give each link room for a miss.
  The last regular occasion before the deadline is the reserve, never the plan.
  A meeting where the line is only to be raised needs no reserve.
- **Not in a table, not nested, not in a callout.** A cell is neither a
  checkbox nor a queryable field, and the summary reads only lines that start
  the line: an indented line or one inside `> ` is never an item.

A line that writes `[who::]` is under the full contract wherever it stands —
who, state and a date are required, or the event that stands in for the date —
and the bold that opens it is then the subject, not the owner.

**Waiting for an event**, the line carries `⏰ after: <event>` in place of
`[due::]`, by the rule of the old form below: only when the signal will arrive
on its own.

```
- [ ] **<what>** — <details> [who:: <slug>] [state:: sent] ⏰ after: <the event that will signal>
```

`[due::]` holds a date and nothing else: `[due:: after: …]` is a broken date,
and a vault querying `due` would meet text among its dates. If the event might
never come, write both — the event stays in the line as text, `[due::]` is the
day we look again, and the date is what fires.

### Who else needs the answer — `→ hand to:`

When someone besides us waits for the answer, the open line names them: `→ hand to: <who> — <why>; <who> — <why>`
(`→ отдать:` reads the same), before the date.

```
- [ ] **<what>** — <details> → hand to: product — step two; Petrov — the total [who:: legal] [state:: sent] [due:: 2026-09-26]
```

The answer closes the first place it was awaited in, and the others are then seen by nobody. So the write that closes
such a line — `[x]`, `[-]`, struck through, or the line removed — prints everyone it named. Give each of them the
outcome in the same turn, then say so on the closed line: «отдано <who>, <where>» or "handed over to …". The reminder is
silent when the line says that, when a line with one recipient links a letter that carries `sent:`, and when the phrase
moved on to another open line. It never refuses the write.

### A filed ticket keeps an open line until the work is accepted

A file in a `comms/` directory with `filed: <KEY>` in its frontmatter is a filed ticket, whatever the tracker. While the
work is not accepted, some open item in the pending files holds that key, whole: `ABC-12` is not found in `ABC-123`.
Closing the line about your own step (“second wording of the description”) is how the delivery is lost: rewrite the line
to the next step, or add one for the delivery. Two violations:

- a ticket **filed since `HEAD`** with no open item holding its key;
- **the last open item with the key** closed or removed while the ticket's file has no `accepted:`.

| Field in the ticket's file | Says |
|---|---|
| `accepted: <YYYY-MM-DD>` | the work was accepted; no line is owed any more |
| `no-open-line: <reason>` | none is owed at all: another team delivers it, it was withdrawn |

An old ticket with no line and no mark is left alone until its last line is closed. A `filed:` that holds no key (a
date) is not checked.

### The old form, read during the transition

Lines written before the full form are read as before and give an item with no
state. New lines are written in the full form; an old one is rewritten when it
is next touched — the check after a write looks at new lines only.

```
- [ ] <flag>? **<owner>** — <what, and what we do when the date arrives> ⏰ 2026-09-26
- [ ] <flag>? **<owner>** — <what> ⏰ after: <the event that will signal>
- [ ] <what> (due: 2026-09-26)
```

**Owner.** Whose ball it is. One of: a wikilink to a profile
(`**[[../../people/ivan-petrov|Petrov]]**` — a person is always written this
way, so the summary groups by *person* rather than by how the sentence
declined their name), an emphasised name from `comms.owners`
(`**research team**`, `` `product` ``, `**agent product**`, `**legal**`), or
"we"/"мы" for something on our side (`**We (platform team)**` — the parenthesis
qualifies, it does not rename).

**The owner opens the item.** A person linked further into the head is the one
being told, asked or written to — «Tell [[…|Petrov]] that the check passed»,
«Ask [[…|Petrov]] about TLS», «Second letter to [[…|Petrov]]: …» — and the ball
is ours. Put the owner first, or the summary will file the item under whoever
the sentence mentions. Flags before the owner (`🔴`, `🆕`, a date marker) are
stepped over, and so is an event marker together with its event:
`⏰ после: доступ подтверждён — **echelon** — …` is owned by `echelon`. An event
with nothing after it names what we wait for, not who owns the item.

**Date.** `⏰` plus an ISO date. It is a **review date, not the counterparty's
deadline**: the day we come back to this if nothing has happened. Say what we
do then — «→ followup», «→ raise at the regular», «→ escalate to X».

**An event instead of a date** — `⏰ after: <event>` — only when the signal will
arrive on its own (a transcript, a reply to a letter already sent, a ticket
shipping). If the event might never happen, put a date.

**Waiting for a meeting's transcript or record, name the meeting by its directory**, and open
the event with what is awaited: `⏰ after: the transcript of meetings/2026-11-05-legal` (a link
to a file in it does too). If the meeting is then called off (`cancelled:`,
`/vdm-comms:meetings`), the line would wait for ever, and the summary names it, as it names an
item whose `at::` / `plan::` is that meeting: the session-start line counts them, `--lint` and the
full view give the file, the line and the reason. "The transcript of the regular on 05.11" names
no directory, and nothing is guessed from it.

**`(due: YYYY-MM-DD)`** is the crystal suite's own form and means the same
thing. Both are read; neither is converted. `⏰ after:` cannot be written as
`(due:)`, which is why two forms exist rather than one.

**Without a date an item is a note, not a hook.** Its place is a backlog file,
not a section that promises to fire.

## Promises made at a meeting

They go into the `index.md` of the track they concern, not into the meeting record. The record
links to them. The summary reads tracks and declared series, not records, so a dated line left
in a record fires nowhere. The meetings linter reports it as an error while this summary is on
(`/vdm-comms:meetings`).

## The next meeting of a series

Each declared series may carry `next: YYYY-MM-DD` in its frontmatter — the date of its next
meeting, written by a person. The summary then shows:

- **series meetings within 7 days**, and whether each already has an `agenda.md` or `prep.md`
  in `<meetings-dir>/<that date>-*/`. A meeting tomorrow with no agenda is flagged 🔴 and named
  in the session-start line — the same weight as an overdue item;
- **a `next:` that has passed** — the field now says something false about the future; write
  the following date;
- **a `next:` whose meeting is `cancelled:`** — named the same way: write the date of the next one.

With `comms.meeting-rules.deferrals` named (`/vdm-comms:meetings`, *A topic put off too many
times*), the full view lists the topics of every declared series' queue whose counter reached the
limit, and the session-start line counts those of a series that meets within 7 days — while its
agenda is being built. They do not go into it.

Nothing is computed from `cadence`: "as questions arise" was once read as "no more regulars",
and that is exactly the promise this field exists to make explicit.

## The agenda's ladder

An agenda grows: a **skeleton** of the lines to touch a week ahead, the meat — a **draft** —
two working days ahead, and **approved** if the owner had the time to read it (the owner,
2026-11-24). The stage is `prepared:` in the meeting's `agenda.md` (`/vdm-comms:meetings`).
For every meeting directory dated today or later, not yet held (no `index.md`) and not `cancelled:`, the summary
counts the working days to it and compares the stage with what the ladder owes:

| Working days to the meeting | Owed |
|---|---|
| 8 or more | nothing yet |
| 7 to 3 | `skeleton` |
| 2 or fewer | `draft` |

`approved` is never owed: a meeting goes by the draft when there was no time. An agenda that
writes no `prepared:` is never behind — the field is soft until the agenda names it. A meeting
with no agenda, no prep and no `questions.md` is behind once a skeleton is owed.

**A meeting the owner only reads owes nothing** — `presence: read` in its files
(`/vdm-comms:meetings`): no stage, no pitch, and its series is not named as meeting without an
agenda. One with `questions.md` and no word on whether the owner goes is listed with "our
questions" and is not behind. Once held, either waits for its record like any other.

**Working days are Monday to Friday.** Holidays are not known here yet, so after a long break
the count says more days than there are, and the signal comes late — before a meeting on
9 January it fires on the 7th, not on 30 December. Holidays come with the shared date layer.

The session-start line names a meeting **two working days or less** ahead whose agenda is
behind, or that has a spoken topic (`pitch: true`) and no `pitch*.md` beside it:
`agenda not ready, 2 working days or less: 2026-12-04-sb (skeleton, no pitch)`. A series
meeting already named as having no agenda is not named twice.

**A thread knows its meeting; the agenda does not list threads.** An open line knotted on a
meeting ahead — `[at:: meetings/<date>-<slug>]`, `[plan:: meetings/<date>-<slug>#<id>]` — is
checked against that meeting's files:

- a `plan::` id that no file of the meeting declares (` ^<id>` closing a line, or
  `id: <id>`) points at nothing; one that is declared is the thread's place in the plan;
- otherwise the thread is in the agenda when its track — its `[track::]`, else the file it
  lives in — is one of the agenda's tracks (`tracks:` and `topics[].track`). A thread in a file
  at the project's root with no `[track::]` has nothing to compare and is left alone.

`--lint` names each such thread; the session-start line counts them.

## Counterparty items first

In a file that carries both, the section where **the ball is with them** comes
before the section where it is with us. Not cosmetic: an item waiting on someone
else decays while we do nothing, and the only thing that recovers it is being
read first. Our own actions are recoverable at any time by doing them.

The same ordering is why the owner is mandatory in a waiting section and
defaults to "us" in an action section — an action section has already said whose
ball it is, and repeating it on every line is noise. A line in the full form says
it itself, in `who::`, and the section around it no longer decides.

`--owner` reads the same way: **people first, then the names in `comms.owners`
in the order listed, then us, then items nobody owns.** A name that stands for
our own side — the maintainer's — goes last in `owners`, and lands right before
"us".

## Configure before using

Nothing runs until the project says where its open items live. There is no
sensible default: three repositories keep them in three different shapes.

`.claude/vdm-plugins.json` → `comms`:

```json
{
  "comms": {
    "pending-paths": ["tracks/*/index.md", "docs/tasks/*/*.md"],
    "pending-sections": {
      "waiting": ["Ожидаем"],
      "action": ["Наши действия", "Требует действий"]
    },
    "owners": ["research team", "legal", "product", "John"],
    "people-dir": "people",
    "pending-draft-days": 3,
    "pending-transcript-days": 45
  }
}
```

| Key | What it does |
|---|---|
| `pending-paths` | globs, relative to the repository root. Empty = the whole pending half stays silent. Narrow: the session-start hook must read them within its deadline (§ The two hooks) |
| `pending-sections` | headings, matched by **prefix**, so `Ожидаем` covers `## Ожидаем ответы` |
| `owners` | the names that count as owners; also the order groups appear in (your own name last) |
| `people-dir` | where profiles live, for the wikilink form (default `people`) |
| `pending-draft-days` | age at which an unsent draft is reported — any `*/comms/*.md` whose frontmatter says `draft: true` or `sent: false` and carries no `sent:` value; `0` switches it off |
| `pending-transcript-days` | window for "held, no transcript yet": a meeting in the last N days (today's excluded) with no `transcript*` file beside it, no `transcript:` in its `index.md` and no `cancelled:` in its role files. Default `0` — off |

Once `pending-paths` is set, the **queue of every declared series**
(`<meetings-dir>/<series>.md` for each name in `comms.series`) is read too — a
promise made at a meeting waits there for the next one. It comes from the
declared list, not a glob: `meetings/*.md` would also match the directory's
README, whose prose explains the marker.

`owners` is a whitelist for a measured reason: across 304 live items a bold
fragment was the **subject** at least as often as the owner
(`**Decide the fate of PROJ-5168**`), and no structural rule separates the two.
Names are printed in the spelling you list here, so a group does not split in
half over capitalisation.

## Two scopes, and what a section changes

* A line **inside a declared section** is under the full contract: owner and
  date are both required.
* A line **in the full form** (`[who::]`) is under it wherever it stands, and
  needs `state::` too.
* **Anywhere else** in a `pending-paths` file, only a line that already carries
  a marker is an item at all, and the only violation available is a broken
  marker.
* **A table row carrying a marker** is an item too — a queue of topics is a
  table, and its promise sits in a cell (`| 2 | the status of X | … | our
  promise, ⏰ 22.09 |`). It is never a strict one: a table has no checkbox and no
  head for an owner. Its date is read from the marker's own cell, not from the
  next column's.

That is the suite's standing law — soft until named, binding once named —
applied to a heading, and in the full form to the line itself. Declaring `## Ожидаем ответы` is the act that makes
everything under it an obligation. Without a declaration a checkbox is just a
checkbox, and a linter that fires on every checkbox in a repository is one that
gets switched off, which costs the real findings too.

## Use

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh"              # overdue · 7 days · by event
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --owner      # grouped by owner
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --all        # everything, including far-dated
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --lint       # contract violations, whole repo
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --json       # for scripts
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh" --print-contract
```

**When to run it**: at the start of a session (the first question is always
"what is waiting"), before preparing any recurring meeting, and before closing
a session.

**`--json` is a contract.** Other tools read it — echelon builds the tension of
threads from it — so a key is added freely, while a key renamed, dropped or
given another meaning is announced to its readers first. Read it by key and
skip the keys you do not know. Top level: `today`, `items`, `drafts`,
`meetings_without_transcript`, `series_upcoming`, `meetings_upcoming`. A draft carries `file`, `age` and
`initiative` — the reason as the letter gives it, `""` when its field gives none, `null` when the letter has no
such field. Every item, a table row
included, carries the same keys, `null` where the line has none: `file`,
`line_no`, `section`, `strict`, `full`, `owner`, `owner_kind`, `owner_key`,
`due`, `date_kind`, `state`, `nudges`, `track`, `at`, `plan`, `knot`, `text`,
`line`. `due` is the review date; `date_kind` is the form it was written in
(`iso`, `dmy`, `loose`, `event`, `broken`, `none`), not whether it is a
deadline — that is `knot`, the knot's date in ISO, or `null`. `at` and `plan`
are the values as written. A series meeting ahead carries `series`, `date`,
`days`, `passed`, `prepared` — the path of its agenda, `questions.md` or prep — `stage`
— its agenda's `prepared:` —, `cancelled` — why that meeting did not take place, or `null` —, `presence` and `file`. A meeting ahead (`meetings_upcoming`)
carries `meeting`, `date`, `series`, `workdays`, `stage`, `owed`, `behind`,
`agenda`, `pitch`, `pitch_owed`, `questions` — the path of its `questions.md`, or `null` —,
`presence` — `attend`, `read`, or `null` when nobody has said; with `read` the ladder owes nothing, so `owed`
is `null` and `behind` and `pitch_owed` are `false` — and `not_in_agenda` — the `file:line` of each
thread knotted on it whose track its agenda is not on (see *The agenda's
ladder*). The key sets are held by the plugin's tests.

**A draft the owner did not ask for** — `initiative:` in its header (`/vdm-comms:meetings`, *Start a draft from the
scaffold*) — is listed with `↗ not asked for — send or withdraw: <why>`, and the session-start line says how many of
the unsent are such. Put that question to the owner, not "shall I send it"; "no" deletes the file.

## The two hooks

**Session start** prints one line when something is overdue, falls due within a
week, was written and never sent, was held without a transcript (when that
window is on), has an agenda behind its ladder two working days ahead, or is a
thread knotted on a meeting its agenda or plan does not cover — and nothing at
all otherwise. A dated item
becomes overdue by the calendar turning, not by anyone writing a file, so there
is no tool call to hang it on; session start is the only moment available and
also the right one. An ordinary or focused session with a live HQ session of its
project on this machine (`VDX_HQ=1`, `vdx ai --hq`) gets none of this, nor the line
about artefacts behind the meetings: they are that session's to see.

**The counts say whose they are**, owners named as in `--owner`, the most
first, three of them and the rest summed:
`[comms] pending: 5 overdue (агент 2 · Olga 1 · legal 1 · others 1) · 1 due within 7 days (us 1).`
An agent that keeps its own checks under `[who:: <its name>]` sees them at the
start of a session, apart from the owner's. Field case (a vault, 2026-10-24):
three checks of a page, dated 8, 14 and 20 October, done by nobody — one number
did not say whose they were.

**It has a deadline, and says when it hits it.** The harness stops a
session-start hook at its timeout (30 s here) without a word, and a check that
was stopped reads like one that found nothing. So the hook runs its two reads —
this summary and the `now.md` check — side by side and gives them 25 s. Past
it, the line is `[comms] pending: NOT CHECKED — stopped at the session-start
hook's deadline after N file(s)…`, and `comms-now: NOT CHECKED` for `now.md`. A
check that finished but took over 10 s says so too. Both mean that
`pending-paths` reads more than the hook can: a `**` over an archive is the
usual cause. The same vault: `wiki/** + archive/** + projects/**` over 22
thousand notes took 18 s, `wiki/**` with `projects/*/tasks/**` about 3. Point
the globs at the files that hold obligations, not at the tree.

A second line names **sent letters edited since their commit**: a file in a
`comms/` directory whose frontmatter carries `sent:` (outgoing or inbound) and
whose working tree differs from `HEAD` — modified or deleted, with `+N/−M`. A
sent letter is the record of what went out. An edit that syncs it with what was
really sent is made in the same turn and committed with it; an edit that
outlives the session is almost always an accident. Field case (2026-10-06): the
name of another letter landed in a sent one from an editor, past every hook,
and lay there 20 days while every session committed around the ` M`. When the
line appears: `git diff -- <path>`, then commit the sync or restore the
accident (`git checkout -- <path>`). A new letter staged and never committed is
not named — that is usually another session's work in flight. This line does
not need `pending-paths`.

**After a write** the contract is checked on **new lines only** — lines that are
not in `HEAD` — and a violation is returned to the assistant as feedback. The
old tail is deliberately out of scope: every repository that keeps open items
has one, it predates the contract, and re-reporting it on every edit is how a
linter becomes background noise. Fix the tail as a migration, not as a hook.

**What a write closed** is asked at the same moment (*Who else needs the answer*, *A filed ticket*), after Write and Edit
and after a shell command too: on two projects' transcripts of December 2026 the shell closed items about twice to three
times as often as Edit did. After an Edit only that edit counts. After a shell command the comparison is with `HEAD`, for files
that changed while it ran, so the reminder repeats at the next command that writes the file, until the line is answered
or committed. Not seen: a file closed and committed by one command, a file git does not hold, an edit made outside the
session. The contract of new lines is still checked after Write and Edit only.

Both hooks stay silent in a project that has not set `pending-paths`, except
for the line about edited sent letters. The
blocking one fails **closed**: if it could not run, it says `NOT CHECKED` and
blocks rather than exiting quietly, because "the check failed" and "the check
did not run" are different events and only the first is what a clean exit means.

## The live `now.md`

A project that declares `comms.now` gets `signals/now.md` — the owner's state,
rebuilt from the same items this skill reads, so the owner opens one file instead
of asking what hangs:

```json
{ "comms": { "now": {
    "owner": ["владелец"],
    "instructions": "docs/how-to-work.md",
    "path": "signals/now.md"
} } }
```

`owner` names what the items call the owner — the one thing the order of
`owners` cannot tell. `instructions` is the file that says how to work with
`now.md`; it becomes the first line. `path` defaults to `signals/now.md`.

What goes where:

- **Your move** — items owned by the owner; another owner's item whose date has
  passed, lifted and saying whose it was; every unsent draft, since what goes out
  in the owner's name waits for the owner; and the collector's tasks on the
  owner's turn (`echelon mine`: Jira mentions, MRs, chats, letters) — they bypass
  the homes. A task an owner's item already carries is not shown twice.
- **Today and tomorrow** — the calendar (`echelon soon`): the machine's time
  first, Moscow in brackets; the project's meetings in bold, the rest dimmed, a
  cancelled one struck; then every item due on those two days.
- **Led by others** — the rest, by owner.

An item shows its start, not its paragraph (owner, 2026-09-30): the first
sentence, at most about 200 characters, marked «…», its date kept — the full text
is one click away, in the home. An incomplete collection says so in its block;
an empty calendar from an incomplete collection is not "no meetings".

echelon is found at `ECHELON_BIN`, else `comms.now.echelon` (a path; `false`
switches it off for the project), else `$ECHELON_HOME/bin/echelon`, else as the
agent whose intercom directory entry declares the role `access-layer` —
`bin/<its identity>` in its checkout on this machine (the vdm plugin's
`/vdm:intercom role access-layer --path` answers the same). When it cannot be
reached the build still runs and the file says what is missing.

Build it with `"${CLAUDE_PLUGIN_ROOT}/scripts/comms-now.sh"` (`--stdout` to look
without writing). It is a command, not a hook — the plugin's hooks write no
project files: the collector runs it after a pass (`after_pass` of the project),
and a session runs it when told `now.md` is behind. The frontmatter carries
`built:` and `your-move:`, which the session-start line reads, and `homes:` — a
digest of the open items and drafts it was built from. `now.md` is never edited
by hand: an item's text lives in its home.

**Behind.** After a write that changed the items of a home, the hook says
`now.md is behind the homes — rebuild it`; session start says the same when the
homes changed outside a session (a box ticked in Obsidian). Rebuild when told.
The comparison is by content: touching a file, or editing prose that holds no
item, is not a change. `comms-now.sh --check` asks the same question by hand.

**Block ids.** An item links to its line when the line ends with a block id —
`^a3f`: a letter, then two letters or digits, unique in the project, so the
owner can write "a3f: …" in the chat. When you write or edit an item in a
project with `comms.now`, end it with one:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-now.sh" --new-id        # a free one; --new-id 5 for five
```

The linter names a new or edited item without an id, and an id used twice in
the project. An item without an id shows in `now.md` as `file:line`.

The items that are already open are marked once, **on the owner's word** — it
writes the homes, and the diff shows every line it touched:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-now.sh" --assign-ids --dry-run   # how many, where
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-now.sh" --assign-ids
```

Only the lines that get an id change; a closed item and a table row are left
alone.

**Replies.** The owner may answer straight in `now.md`: a line starting `>>@ai`
under an item. A rebuild keeps it under the item with the same id; when that
item is gone, it moves to the top, under «replies without an item». Answer it as
a chat message about that item, then delete the line.

## What it does not do

- **It does not read your tracker.** A ticket status on the line is what was
  written there, not what the tracker says now.
- **It does not judge whether an item is still meaningful** — only whether it
  can fire. An item pointing at a letter that already carries `sent:` is
  reported as suspicious, not closed.
- **It does not translate.** What it writes into the repository is governed by
  `comms.labels`; what it prints to you is a diagnostic and stays in English.
- **It does not migrate formats.** `⏰` and `(due:)` both stay as written.
