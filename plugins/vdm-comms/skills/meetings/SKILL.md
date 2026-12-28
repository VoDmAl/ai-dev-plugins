---
name: meetings
description: "Meetings and correspondence discipline for a repository that keeps them as files — meetings/<date>-<slug>/ with agenda/prep/index, per-series files, and comms/ letters on tracks. Use when writing or fixing a meeting file, when the contract linter reports a violation, when parsing a held meeting's transcript into its record and tracks (a subagent's prompt template, the check of its report, the «Unclear» block), when onboarding a repo that already has a meetings tree, or when the user asks what shape a meeting file should have. Triggers include: «контракт встречи», «линтер встреч», «завести встречу», «протокол встречи», «разбор встречи», «разобрать расшифровку», «письмо в comms», «черновик письма», meeting contract, meeting lint, parse a meeting, onboarding meetings."
license: MIT
---

# meetings — the contract over a meetings tree

## Purpose

Three repositories independently grew the same model: meetings as directories,
a file per series, letters in `comms/` beside each track. They also grew three
copies of the tool that holds it, and the copies drifted. This plugin is the
one home for that tool; this skill is what the assistant needs to work inside
it.

**The contract is a FLOOR.** Extra frontmatter keys, extra sections, extra file
classes are never violations. A project layers its own conventions on top and
the linter stays silent about them. Only what is MISSING or CONTRADICTORY is
reported.

## The shape

```
<meetings-dir>/                     default: meetings/
  INDEX.md                          registry — generated (see /vdm-comms:index)
  <series>.md                       one file per series, type: meeting-series
  <YYYY-MM-DD>-<slug>/
    prep.md                         before, for the owner: reasoning, branches
    agenda.md                       before, for the owner at the meeting: order, owners, warnings
    pitch.md, pitch-v2.md           before, for the counterpart: what is said aloud
    questions.md                    before, for the owner: what we ask of a meeting they only read
    index.md                        after: the record
    anything-else.md                raw material — NOT under contract
```

**The role comes from the FILE NAME, not from `type:`.** `index`, `prep`,
`agenda`, `pitch[-vN]`, `questions` are role files and owe the contract whatever their
`type` says; everything else in the directory is raw material (transcripts,
handouts, checklists) and is left alone. This is not a detail: one field
repository keeps thirteen transcripts with no frontmatter at all next to its
meetings, and another grew its own `type` vocabulary — keying the contract off
`type` would have shouted about both while leaving the real role files
unchecked.

## Who reads which file

The role files are split by **who reads them**, not only by phase. A file read by
two audiences at once is the defect: the owner could not use an agenda as it
stood half an hour before a meeting, because the internal and the external were
mixed in one sentence, and the clean pitch was assembled minutes before it began
(command-center, 2026-10-01).

| File | Read by | What it holds | Test |
|---|---|---|---|
| `prep.md` | the owner, before | the reasoning, objections and answers, the tree of branches | — |
| `agenda.md` | the owner, at the meeting | the order, the owners, where each topic comes from and what we need from whom, what to do when someone is missing, warnings; internal wording is fine. No speech | would the owner mind the counterpart seeing it? It is not for them anyway |
| `pitch.md` | the counterpart, on the owner's shared screen | only what is said aloud or shown on the screen; headings are the topics as the counterpart knows them — from the letter, if there was one | every line can be read to them as it stands, and the whole file — properties and links — can be on their screen |
| `questions.md` | the owner, before a meeting they do not go to, or have not said whether they go | our questions to the organizer: no order, no timebox; `must` is how much the answer matters to us | each could go to the organizer as it stands |
| `index.md` | the participants, later | the record | it may be forwarded to anyone who was there |

**Does the owner go? `presence: attend | read`** — in the frontmatter of the
meeting's role files, and only by the owner's word: `read` is "I do not go, I
read the record". A calendar does not say it: an owner who wants the recording
accepts every invitation (three agendas of one day, one of them for a meeting
the owner had said they would not be at — "it confuses", 2026-12-07). No word
yet — no key: that is "not known", never `attend`; until the word comes, what we
have to ask is a `questions.md`, not an agenda.

- **`read`** — no `agenda.md` and no `pitch*.md`; before the meeting either
  nothing or `questions.md`, after it the record as always, saying the owner was
  not there. The linter refuses the two files while the meeting is ahead; one
  that was held keeps what it had. The agenda's ladder does not call it, and the
  registry and the track pointers say "read" after its title.
- **The record's word wins** (`index.md`): it says what happened. Files written
  before the meeting that disagree are an error, and so is a value outside the
  two; the meeting is then treated as any other.

**Whose meeting is it? `organizer:`** — who runs it, in any words, when it is
not the owner; the plugin does not guess. The order of topics there is the
organizer's, and we do not set one for a peer (the owner, 2026-11-19: "it is their
meeting — they are the organizer, so the agenda is not mine"). So:

- what we prepare is **our list of questions**: `questions.md`, or `agenda.md`
  when the owner goes, started from the `questions` template either way — it has
  no "if not everyone came" and no "if time runs short";
- it reaches the meeting as **a message to the organizer** — a draft in the
  track's `comms/` — or as blocks on the board the meeting is prepared on;
- `must: true` there is our importance, what we do not leave without asking. It
  is not a place in their order, and is not shown to them as one;
- do not report it to the owner as "the agenda is ready".

**A topic of the agenda opens with where it comes from and what we need** — who
raised it, when, what they saw, why now, in plain words; then one action, from a
person by name. These are facts to answer from, not speech: an owner went through
a call by an agenda of ready phrases, and a question back had no answer (an HQ,
2026-12-21). A topic added on the day of the meeting reaches the owner as the
topic's text, not as "added". The project's `topic-lines` checks the two lines.

**A topic the owner has not decided is a question to them, not an agenda line
"yours to decide"** — asked with a recommendation while the agenda is a skeleton
or a draft. No answer by the meeting: an optional topic goes to "Not raised" with
that reason; a `must` one stays, saying what is undecided and what can be said
without it, and the owner is told so. It is never dropped in silence.

**An ask in an agenda topic is measured before it is asked.** A question to
someone about the state of their system — a version, a config, a count, a
status — is first measured with your own tools (`/vdm-comms:letters` § 7): the
agenda carries the fact, and the ask is for what only they have. The same holds
for "most" and "only": from a source that counts everyone.

**A series' agenda also names what was settled by letter since the last meeting.**
The queue holds only what is open, so a question closed in between leaves it and
nobody at the meeting sees it done. Gathering the agenda, read the letters of the
series' tracks since the previous meeting: a significant question closed with these
people goes into a block of its own, one line and the letter, no ask, as a result
both sides share. Nothing of the kind, or no letters: no block. The day before, look
at the tracks again and bring in what moved. The owner, 2026-12-22: it sets a
positive tone.

**The pitch is the file that can be shown; the agenda and the prep never are.**
The owner shares the whole editor window with the pitch open (2026-10-29): its
properties are on the screen and every link in it opens there. So the pitch
holds nothing internal anywhere in the file — no tactics or notes but the one
block below, no "not in
the track", no track names and no `tracks:` value, no link to the agenda, the
prep, a letter, a track or a profile. The tracks live in the agenda's
properties. A diagram or an image the counterpart has seen is embedded in the
pitch, not in the agenda. The linter holds this for a meeting not yet held: a
`tracks:` value or a link into the project in a pitch is an error, while an
embedded image, an outside URL and an anchor within the pitch are fine, and the
project's `required-keys` are never asked of a pitch. Words that mark the
internal in a project's own language — ⚠️, "not in the track" — go into its
`internal-markers`.

**One exception: a folded block about the last update.** When a pitch changes
after the owner has read it, the first thing under its heading is a note to them
— what changed in the text, and what to watch (the owner, 2026-11-19: "a
collapsible block with a neutral name, but visually very noticeable, at the top
of the document"):

```markdown
# <Meeting> <date>

> [!warning]- Обновление 19.11
> **Изменено в тексте:** …
> **Обратить внимание:** …
```

`> [!warning]- Update 19.11` in English. One block, folded (`-`); the title is
the word and the date and nothing else, since folded it shows its title; no
changes — no block. The next update replaces it, it does not add a second. The
linter holds the form for a meeting not yet held.

The exception is for a note, not for what may be on the screen: the block can be
unfolded while the screen is shared. A link into the project — a `[[KEY]]` of a
ticket too — and a word from `internal-markers` are errors inside it as anywhere
in the pitch. Where a point comes from is written in the agenda; a ticket is a
link to its public or work address, `[KEY](https://…)`.

**The pitch is outgoing text, spoken.** It goes by `/vdm-comms:letters` line by
line: the cutting pass, no denial of motives, no reference to an unanswered
question, no internal corrections. Tactics, "what I do not say" and the record
of edits between versions go to the agenda or the prep, never into the pitch.

**A topic's `name` is neutral: the subject, as the counterpart would name it** —
no position, tactic or ball status. The one string is the heading read on the
screen, the anchor links point at, and the heading of the record that may be
forwarded. A second, "spoken" name would split the anchor in two; a neutral one
serves all three. "Passwords: the request from sales", not "Pressure on
passwords: we hold the line".

**The pitch names the agenda's topics; it is not matched by order.** Its
`topics:` is a list of the topic names it speaks, in the order spoken; an agenda
topic that is spoken says `pitch: true`. The names are plain strings: the pitch
only refers to topics the agenda declares, and `topic-sections` never asks a
pitch for `## Topic N. <name>` headings — its headings are the counterpart's:

```yaml
# agenda.md                          # pitch.md
topics:                              topics: ["Password policy"]
  - name: "Password policy"
    track: projects/auth
    pitch: true
```

**Start a meeting file from the template** — `agenda`, `prep`, `pitch`,
`questions` or `index` — not from a neighbouring meeting:

```bash
cp "${CLAUDE_PLUGIN_ROOT}/templates/meeting/agenda.md" meetings/<YYYY-MM-DD>-<slug>/agenda.md
```

The templates carry the split: the agenda's own sections for a missing owner and
for time running short, the pitch's guidance in comments of its frontmatter so
that no line of its body is anything but speech. Write them in the project's
language.

## What the linter enforces

| Rule | Level |
|------|-------|
| a meeting lives in `<meetings-dir>/<YYYY-MM-DD>-<slug>/` | error |
| `date:` present, parseable, equal to the directory's date | error |
| `index.md` exists **only if the meeting is in the past** and is not `cancelled:` | error |
| `cancelled:`, when present, holds a date that is not ahead of today, and a reason; the key is not spelt `canceled:` | error |
| a meeting is `cancelled:` and has a transcript | warning |
| `presence:`, when present, is `attend` or `read`; the files of a meeting not yet held agree on it | error |
| a meeting ahead with `presence: read` has an `agenda.md` or a `pitch*.md` | error |
| `organizer:` is `true` or `false` — it names nobody | warning |
| `series:` is one of the declared series (when the list is configured) | error |
| each track in `tracks:` resolves as `<track>/` **or** `<track>.md` | error |
| a track's first segment is a configured root (when configured) | error |
| `topics[].track` is one of this meeting's `tracks:` | error |
| a pitch of a meeting not yet held carries a `tracks:` value, or links into the project — an embedded image, an outside URL and an anchor are fine | error |
| the update block of a pitch of a meeting not yet held is not one folded `[!warning]- Update DD.MM` / `Обновление ДД.ММ`, first under the heading, with text in it | error |
| a pitch's `topics:` names a topic no other role file of the meeting declares | error |
| an agenda topic says `pitch: true` and no `pitch*.md` beside it lists it | error |
| a series file's `slug:`, when present, disagrees with its file name | error |
| a series file's `next:`, when present, is not a date (`YYYY-MM-DD`) | error |
| an agenda's `prepared:`, when present, is not `skeleton`, `draft` or `approved` | error |
| a role file holds a **dated promise** (`⏰` / `(due:)`) while the pending summary is on and does not read that file | error (warning on a `migrated_from` record) |
| `type:` on a role file is not `meeting` | warning |
| a declared series has no `<meetings-dir>/<series>.md` yet | warning |
| a topic has neither a track nor `tail: true` | warning |
| the body of a series file | never checked |

**A dated promise does not live in a meeting record.** Promises made at a meeting — "we come
back with questions before the next regular ⏰ 17.09" — belong in the `index.md` of the track
they are about. The record keeps a link to that hook and nothing else. The reason is
mechanical: once `comms.pending-paths` is set, the pending summary reads the tracks and the
declared series, **not** the meeting records. A `- [ ] ⏰ …` left in a record surfaces nowhere.
That is how a promise to a lawyer went unseen until the evening before the meeting it was
due for, and why the next day 25 more such lines were found in the same repository. The
linter names the line and the meeting's tracks. If a project really wants its records read,
it adds them to `pending-paths`, and the rule steps aside for exactly those files.

**An agenda names its stage.** `prepared: skeleton | draft | approved` in `agenda.md` — a
skeleton of the lines to touch, each with its owner; a draft whose topics grew the meat,
statuses checked at their source; approved once the owner read it. Who gathered it and when
goes into a comment beside the value. The stage does not hold the meeting up: with no time to
approve, the meeting goes by the draft. The pending summary compares it with the ladder —
a skeleton a week ahead, a draft two working days ahead — and names an agenda behind it at
session start (`/vdm-comms:pending`, *The agenda's ladder*). An agenda without the field is
never behind; a value outside the three is an error, since it compares with nothing.

**A meeting that did not take place says so.** The directory's date passes whether or not
anybody met, and every check then takes the meeting for held. So the frontmatter of any role
file of the meeting — the record if there is one, else the agenda or the prep — gets

```yaml
cancelled: 2026-11-05 — the lawyer is ill, asked by letter instead
```

The date is the day it became known, not a new day of the meeting; the reason is required.
Quote the value when it holds a colon. Then nobody asks for the record, the transcript, the
promises section or the next stage of the agenda, the registry and the track pointers say
"cancelled", and the pending summary names what still waits on the meeting. A value with no date
or no reason is an error and cancels nothing: the signals stay on. Words in the body
("did not take place") are not read. Do not write anything into `transcript:` to silence the
summary: that is a false record. The crystal that prepared the meeting is closed as after a
held one (step 8 of *Parsing a meeting*): what is needed without the meeting goes into its track.

**A moved meeting is the same field in the old directory**, the reason naming the new one:
`cancelled: 2026-11-05 — moved to meetings/2026-11-12-legal`. The old directory is not renamed —
tracks and letters link to it; the new day gets a directory of its own, and the series' `next:`
the new date. The crystal that prepared it goes on, its dates counted from the new day.

**A series names its next meeting.** `next: YYYY-MM-DD` in the series file's frontmatter —
written by a person after each meeting, never computed from `cadence`. The pending summary
turns it into "legal — tomorrow — no agenda yet" and, when the date has passed, into "write
the next one". A series whose next meeting is written nowhere cannot be prepared for.

Two of these carry more weight than their one line suggests:

- **`index.md` only for a past meeting.** A planned meeting legitimately has
  only `prep.md` and `agenda.md`, or `questions.md`; the record is written afterwards. A linter
  demanding `index.md` unconditionally blocks every write into a perfectly
  healthy directory, and that phase is exactly the one in which the files are
  being edited.
- **A track may be a file.** In one repository half of the tracks resolve to
  `<path>.md` rather than a directory. Checking `isdir` alone rejects ten live
  tracks, so both forms are tried.

Print the floor at any time:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh" --print-contract
```

Lint by hand — one file, or the whole tree:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh" path/to/meetings/2026-09-21-x/agenda.md
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh" --all
```

Every file named gets one of three answers, and they mean different things:

| Answer | Meaning |
|---|---|
| `✖` / `⚠` | checked, and something is wrong (an error fails the run, a warning does not) |
| `ok` | checked against a rule, and clean |
| `skipped (<why>)` | **nothing on this file was under a rule** — a letter already sent, a letter that attaches nothing, raw material, a file outside the meetings tree |

After a write, the hook hands errors back as feedback (the write stands, the
assistant is told to fix it) and warnings as context that arrives with the tool
result — not blocking, but read. Until 0.9.1 warnings went to stderr, which the
harness does not show the assistant on a successful hook: every warning was read
by nobody.

Read `skipped` as "not looked at", never as "passed". The distinction exists
because a letter linted by hand used to come back empty — and 88 letters with a
broken field were taken for checked.

**Frontmatter is read as YAML**, including multi-line values written as block
scalars (`goal: |` / `goal: >`, with `-` / `+`), and `key: value  # comment`
reads the value, never the comment. A value that simply continues on the next
line without `|` is refused with a message that says so — write it as a block
scalar or on one quoted line.

A `PostToolUse` hook runs the same linter after every write into the meetings
tree, so a violation comes back within one tool call. Treat that feedback as
the contract speaking, not as noise — and fix the file rather than working
around it.

## A project's own rules — `comms.meeting-rules`

Above the floor, a repository can name its own conventions, and the linter then
enforces them. Each rule is **off until named**; none of them is part of the
floor, because none of them was shared by all three field repositories.

| Key | Value | What it enforces |
|-----|-------|------------------|
| `forbidden-keys` | list of keys | a retired key (`gap`, `sent`, …) in a meeting file or a topic is an error |
| `people-profiles` | `true` | every `people`, `absent` and `topics[].owner` has `<people-dir>/<slug>.md`; a series file's `counterparts` too — as a **warning**, the verdict of the linter this one replaced |
| `topic-owner` | list of roles, e.g. `["agenda"]` | every topic in those role files names an `owner` |
| `tail-owner` | `true` | a topic with no track names an `owner` — who holds it on their side |
| `max-must` | a number | an agenda carries at most that many `must: true` topics |
| `topic-track-line` | a prefix, e.g. `"> Track:"` | the first line under each `## Topic N.` heading starts with it and carries a link or the word *tail* / *хвост* |
| `topic-lines` | `{"lines": ["**Where from.**", "**What we need from"], "since": "YYYY-MM-DD"}` | every `## Topic N.` section of the `agenda.md` of a meeting still ahead, on or after `since`, has a line opening with each of these and going on with text; a template's `<…>` is not text. An error; a warning while `prepared: skeleton` |
| `series-slug` | `true` | every series file carries `slug:` (a slug that disagrees with the file name is an error regardless) |
| `covered-bool` | `true` | a record's `covered:` is `true` or `false` — a warning |
| `unique-topics` | `true` | a topic name does not repeat within a meeting — a warning |
| `required-keys` | list of keys | keys that must be present; `null` and `[]` count as present. Never asked of a pitch: its properties are on the screen, and the agenda carries them |
| `speech-markers` | list of marks, e.g. `["**Pitch**"]` | no line of `agenda.md` holds one: what is said aloud lives in `pitch.md` |
| `internal-markers` | list of marks, e.g. `["⚠️", "for myself", "not to say"]` | no line of `pitch.md` holds one, and no topic name does — the pitch is read to the counterpart as it stands, the name is the record's heading. Matched case-blind; `⚠` and `⚠️` are one mark |
| `promises` | `{"heading": "Promises", "since": "YYYY-MM-DD", "none": "No promises"}` | the record lists the promises made at the meeting, each linked to its track item — see *The promises of a meeting* below. Warnings only |
| `deferrals` | `{"column": "Put off", "limit": 3}` | the queue in a series file counts how many times a topic was put off, in the column of that heading; the pending summary lists the topics at the limit, and the linter warns of a counter that opens with no number — see *A topic put off too many times* below |
| `unclear` | `{"heading": "Unclear", "since": "YYYY-MM-DD"}` | a question the meeting left for the owner is a checkbox in that section of a record held on or after `since`; the session-start summary lists the records with open ones — see *Parsing a meeting*. Warnings only |
| `outside-speaker` | `true` | a line of a record that gives words to someone who was not there — see *Whose words, when they were not there* below. Warnings only; Russian only |

A file carrying `migrated_from` was imported as it was: the authoring rules
(`topic-owner`, `max-must`, `topic-track-line`, `topic-lines`, the two marker lists, the
pitch's link to the agenda and `promises`) skip it, and `people-profiles` /
`tail-owner` only warn. Failing a record for predating a convention reports
history as a defect.

### The promises of a meeting

A promise made at a meeting lives in its track, as a checkbox the pending
summary reads; the record lists it in its own section and links to that line.
A dated promise left in the record is already refused (see *A dated promise
does not live in a meeting record*); a promise with no date was seen by
nothing. Field case (command-center, 2026-12-02): of ten promises the owner had
made at meetings and left hanging, three had no line in any track — the record
was written, the promise stayed in its text, and finding them took a pass
through 44 records.

```markdown
## Promises

- Owner: «we send the list» 12:30 → [[../../projects/auth/index#^a3f]]
```

With `promises` named, the linter warns after a write to an `index.md` of a
meeting held on or after `since` (records before it are never looked at):

- the meeting has a transcript — a `transcript*` file beside the record, or a
  non-empty `transcript:` — and the record has no `heading` section;
- the section is empty (an HTML comment does not count);
- a line in it is neither a list item nor starts with the `none` phrase —
  «No promises» unless the project gives its own, matched case-blind;
- a list item carries no `#^<id>` link, or the id is not on a checkbox line
  of the linked file, or that file is not one the pending summary reads.

An item already closed (`[x]`) passes: the promise was kept, and the record is
still edited afterwards. A link with a path is resolved from the record and
then from the project root; a bare name (`[[index#^a3f]]`) is looked up among
the files the summary reads. No `⏰` or `(due:)` in the section — the date
lives in the track.

### A topic put off too many times

A topic that did not happen goes back to the series' queue, and a project may
count the returns there, in a column of its own. Named in `deferrals`, the
column is read: a topic whose counter reached `limit` (default 3) **does not go
into the next agenda**, its skeleton included. It goes another way — a letter
to its owner, an escalation, or out of the queue as not important enough.

The counter is the project's: a person raises it, by the project's own rule of
what counts. A cancelled meeting raises nothing by itself. The cell opens with
the number and may go on (`**3** (20.11; 27.11 — no time)`); empty and `—` are 0.
Two rows are not named, since they were acted on: a topic struck out
(`~~…~~`), and one whose counter cell links the outgoing letter
(`3 — [[../projects/x/comms/2026-12-04-petrov-out|letter 04.12]]`).

### Whose words, when they were not there

Recognition turns a word into a surname, the record says «Петров сказал», and
the next session takes it for a fact. Field case (an HQ, 2026-11-05): a place
name became a person who was not at the meeting, and a conclusion for the owner
was built on that line.

With `outside-speaker` named, the linter warns of a line in `index.md` where
«X сказал / говорил / говорит / сообщил / сообщает» or «по словам X», «со слов X»
names a surname from `<people-dir>/` that is not in the meeting's `people:`. What
to do: check the place in the transcript and put the timecode in the line. Said
elsewhere — the date or a link does; was there — add them to `people:`.

It is silent when:

- the line carries a timecode, a date (`DD.MM`, `YYYY-MM-DD`) or a link, other than
  the link to that person's own card;
- the surname is a participant's, in any case and with any ending;
- a participant's surname cannot be read — no profile, no Cyrillic name in its
  first heading, a first name alone: the whole record is passed over, since the
  person not found may be that participant;
- the surname has no profile, or a first name stands alone. An invented name
  nobody carries is therefore **not caught**: checking names against `people:` is
  the parse's (step 2 below).

Measured on 443 versions of the records of two HQs (2026-12-27): one warning, the
field case itself.

## Parsing a meeting

A held meeting is parsed by the session itself, as soon as its material arrives
— a transcript, notes, the owner's words. Reading a long transcript may go to a
subagent (in one HQ's measurement, 2026-10-07, its parse took about 300 thousand
tokens and twelve minutes); applying it is the main session's, and the owner gets
one block at the end. The steps, in order — the parse's checklist:

1. **First, against what is recorded.** Before the transcript, read the
   meeting's tracks — their notes, open items, the last letters — and the
   series' previous record: the meeting continues a conversation they hold.
   The record sets the frame of a subject; the transcript adds facts to it and
   does not reframe it. The same step stands first in `/vdm-comms:letters` § 13,
   after two projects lost it while it stood fourth there.
2. **Delegate with the contract.** The prompt is a template, filled per
   meeting — `${CLAUDE_PLUGIN_ROOT}/templates/prompts/meeting-parse.md`. The
   subagent:
   - writes only into the meeting's directory, starting from the role-file
     templates with `date:` filled first, and runs the linter on what it wrote;
     tracks, series files and `people/` are not its to touch;
   - reads the tracks before it reads the topics;
   - quotes with a timecode, and from a machine transcript marks the quote
     "recognised"; attributes a line by the speaker markup, never by its
     meaning — with no speaker markup, an attribution is a hypothesis and says
     so;
   - takes a name the transcript gives and `people:` does not for a hypothesis:
     recognition makes surnames out of other words. It is written with its
     timecode and `❓`, never as a person who spoke;
   - writes "decided" only where someone explicitly agreed;
   - writes no dated promise into the record — it returns them as a list;
   - returns a route ready to apply: topic → track → conclusion with its quote;
     the commitments; the owner's decisions verbatim; what is unclear; and a
     "do not apply" list — what it is unsure belongs anywhere.
3. **Check the report before a line of it reaches a track.** Every quote a
   conclusion rests on is found in the transcript by search; a quote from a noisy
   machine transcript is re-read in its context before an argument is built on
   it — recognition swaps words that change the meaning. Every claim about a
   file is checked in the file. A quote not found is not used.
4. **Apply — the main session alone.** Each fact and commitment goes, in the
   same turn, where it changes state (`/vdm-comms:letters` § 13). An item's home
   is found by searching its ticket key, and then its subject, through every
   track and meeting — not taken from the first track that comes to mind. Field
   case (an HQ, 2026-11-30): a review missed the track the item lived in and
   recommended an option on two of the owner's words about it; reading that
   track's notes and decision log in full found three later ones, and the
   recommendation reversed.
   - **Record against ticket**: where the record and a ticket say different
     things, both quotes go side by side, and no choice is made between them —
     that choice is the owner's, or the ticket owner's.
   - **A pending line is closed by a verbatim quote** — who, the timecode, the
     words that close it. No such quote found: the line stays open, with what was
     heard noted beside it.
   - **The promises**: each promise made at the meeting becomes a checkbox in
     its track with a block id, and the record lists it in its promises section
     with a link to it — or says that none was made (*The promises of a
     meeting*).
5. **Doubtful — marked where it stands, asked in one block.** A place the sources
   cannot settle keeps a mark in the text (`❓`, or the project's own callout),
   and its question goes into the record's «Unclear» section as a `- [ ]` item;
   nothing doubtful goes into a conclusion. An answered question becomes `[x]`
   with the answer, and the mark in the text goes. With
   `comms.meeting-rules.unclear` named, the linter names a question that is not a
   checkbox, and the session start lists the records with open ones
   (`/vdm-comms:pending`): without a reader, that block is where a mark drowns.
6. **A series is started by the main session**, never by the subagent: when
   the meeting recurs, or when its topics need more than one meeting. The series
   file, its `next:` and the project's `comms.series` come in that one step.
7. **To the owner, one block**: the «Unclear» questions and the decisions that
   are not ours. Everything else is already applied.
8. **The crystal that prepared the meeting is closed** — a workitem whose goal
   was this meeting, where the project keeps them. Left open, its items only go
   overdue: one stood `in-progress` six weeks after its meeting with twenty of
   them (an HQ, 2026-12-23). Item by item, by what the files show and not by the
   date having passed: done — `[x]`; a promise, ours or theirs — into its track as
   in step 4, or into the next meeting's crystal, the old line linking there; the
   rest — closed with the reason. Then `/vdm:crystal-cut`. In a crystal wider than
   the meeting only the meeting's items are gone through, and it stays open.

Not this plugin's: bringing a transcript from the access layer's snapshot into
the meeting's directory, and the mark "this meeting is being parsed by session
X" — both are the access layer's.

## Configuration

`.claude/vdm-plugins.json` (or `.qwen/vdm-plugins.json`) → `comms`:

```json
{
  "comms": {
    "meetings-dir": "meetings",
    "track-roots": ["projects", "teams", "incidents"],
    "series": ["weekly", "steering"],
    "topic-sections": false,
    "labels": "en",
    "enabled": true
  }
}
```

| Key | Meaning |
|-----|---------|
| `meetings-dir` | where meetings live. Default `meetings`. |
| `track-roots` | allowed FIRST segment of a track path. Empty (default) accepts any. **Not a path template**: depth is unbounded and case is preserved, because real tracks run one to three segments deep and some contain capitals. |
| `series` | declared series slugs. Empty (default) disables the membership check. |
| `topic-sections` | also check that the body has one topic section per topic — `## Topic N. <name>` or `## Тема N. <name>`. Default `false`: body conventions differ between projects. |
| `meeting-rules` | the project's own conventions, off until named — see the section above. |
| `labels` | wording of the files the GENERATOR writes into your repository: `"en"` (default), `"ru"`, or an object overriding individual keys, merged over English. |
| `link-style`, `registry-columns`, `series-columns`, `generate` | how the generated layer writes links, which columns it writes, and which of its three artefacts are this plugin's at all — see `/vdm-comms:index`. |
| `letter-form` | what an outgoing **draft** must carry, per channel — see *The form of a draft* below. Merged over the default key by key. Default `{"email": ["subject"]}`. |
| `markdown-channels` | channels whose receiver renders Markdown, so a line break inside a paragraph is joined there; a draft on any other channel is checked for hard-wrapped paragraphs and for markup it does not show — see *One paragraph, one line* and *Markup the channel does not show* below. Added to the default. Default `["intercom", "gitlab"]`. |
| `date-check` | `false` — a meeting or a draft that names a day is not checked against holidays and absences, see *What falls on the day* below. Default `true`. |
| `holiday-countries` | the countries whose holidays concern this project, as the check names them: `["United States", "Russia"]`. Default: all of them, each with its country. Once named, their public holidays also leave the working days the agenda's ladder counts (`/vdm-comms:pending`). |
| `register`, `language` | who the project usually writes to (`volunteer` \| `executor` \| `peer` \| `arbiter`) and in what language — see `/vdm-comms:letters`. A letter's own `register:` wins over the project's. |
| `enabled` | `false` switches the whole plugin off. |

Fill `track-roots` and `series` from what the repository actually contains. The
values above are placeholders — a project's real ones are its own, and the two
lists exist precisely because no two of the field repositories agreed on them.

Only what genuinely differed between the three repositories is configurable.
Everything else is the floor, in code, identical everywhere.

## What falls on the day

A meeting put on a day, and a draft that names one, hear in the same turn what falls on it: a public holiday or an
observance with its country, the owner's absence, the absence of someone with a profile (`away:`). It comes from the
access layer (`day`), after the write and never instead of it:

```
⚠ meetings/2026-11-26-sync/agenda.md: 2026-11-26 (Thu): Thanksgiving Day (United States, public holiday)
```

- **Asked once, about new dates.** The day of a meeting ahead when its first file is written or its `date:` changes; in a
  draft — the dates of the text it sends that the file did not have before. A write with no new date asks nothing.
- **Not checked is said.** No access layer, no answer in ten seconds, a date past the calendars' end, a holiday calendar or
  a profile that could not be read — a line with the reason. A failure of any other calendar is not mentioned.
- **The date stands** → say why, in the frontmatter:

  ```yaml
  date_ok: ["2026-11-26 — both sides work that day, agreed 2026-11-19"]
  ```

  A date or a range `A..B`, in quotes, with the reason; without one it is an error and clears nothing. In a meeting's role
  file or a track's own file it is a word about the event, and every letter of the project that names the date is silent;
  in a letter — about that letter alone.
- **Which countries** — `comms.holiday-countries`. Until it is named every country speaks: about 84 days of a year, 29 of
  them of the United States (2027).

By hand, about every date of a file: `"${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh" --dates <file.md>`.

## Outgoing letters

Until a letter has left, its file is a draft (`draft: true`); `sent:` is the
record of what actually went out, and `sent-proof:` beside it is what shows it
left:

```yaml
sent: 2026-10-13
sent-proof: <id or link from the sending tool's answer>   # or: owner
```

The proof is the id or link the sending tool answered with — a mail's
message_id, a ticket comment's link, a chat message's id. For what the owner sent
by hand, it is the letter's Message-ID from Sent, or the chat message's id or
`t.me/c/…` link. Or it is `owner`, when the owner said in the conversation that
they sent the letter themselves. A
project that marks drafts the other way round, `sent: false` from the first
day, is read the same: every check that asks "is this a draft?" takes both.

A `PreToolUse` guard refuses a write — a new file, an edit, a rewrite — that
makes `*/comms/*-out.md` sent without proof: not sent before (or no file yet),
`sent:` after, and no `sent-proof:`. It asks at the transition, not of the file.
A letter already sent is history and is never asked for a proof it was written
without: of 616 sent letters in three projects, about 520 carry nothing that
could serve, and nothing can be added now (2026-10-13). The field alone cannot
tell a real id from an invented one; what it does is turn an accidental mark into
a deliberate claim. Until vdm-comms 0.25.0 the guard watched only creation, while
`sent:` was set by an edit — the one path the skill prescribed was unwatched.

The shell is the other road, and the busier one: on this machine's transcripts,
September–October 2026, 322 Bash calls wrote `sent:` into a letter (`sed -i`, a
python `replace`, `cat >` a new file) against 163 Write and Edit. What a command
will leave on disk is not in its text, so a `PostToolUse` check on Bash
(`comms-sent-check`) looks after it: every `*/comms/*-out.md` that differs from
HEAD or is not committed yet, and is sent without a `sent-proof:` that holds while
HEAD does not have it sent, is named back with the same ways out. It cannot undo the
write; it stops the next step — reporting the letter as sent — while the file is
there to fix. It looks only after a command that names `comms`, an `-out.md` or
writes `sent:`; outside a git work tree there is no HEAD, and it says nothing.
An edit in an editor has no tool call at all — it is named after the next such
command.

Since vdm-comms 0.27.0 the field is checked, not only seen. The access layer
writes every send it makes into its journal and answers for an id from it — its
command `sent <directory of the letter> <id>`: 0 a send with this id from this
project is there, 1 it is not (invented, or another project's), 2 cannot tell.
Both hooks ask it when a letter becomes sent with an id, and only 1 refuses: a
"no" about an id the journal never keeps — a link to a ticket comment — would
throw out a real send. What the journal keeps with an id: a mail's
`message_id` (`mail_send`), a chat message's `id` or `link` (`zulip_send`), the
`audit` id of a write into a ticket or a board (`call_write`), the `id` of what
a site created (`api_write`), a chat message's `id` or `t.me/c/…` link
(`tg_send`). `owner` is the owner's word and is never asked
about. The access layer is found as everywhere in this plugin — the agent whose
intercom entry declares the role access-layer, `bin/<its identity>` in its
checkout; with none on the machine, or no answer within ten seconds, the
presence of the field is what is checked. After a shell command only a letter
written in the last five minutes is asked about: one question costs about a
third of a second, and the uncommitted letters of a busy session would be asked
about again on every command that mentions `comms`.

**What the owner sent by hand can be checked too** (vdm-comms 0.42.0). What the
journal does not have, the access layer looks for in the project's mail and chats
as of its last collection: a letter in Sent, a message of the owner's in a chat of
the project, or, weaker, a reply to a letter it has no record of. Such an id gets
the note a `sent-proof: owner` gets, since what left is the owner's text. Its line
on a refusal says what it looked at and as of when. A letter that left after that
moment is refused like an invented id: wait for the next collection or run it now
(echelon: `/echelon:pull mail`), then write `sent:` and the same id again; until
then the letter is a draft. Finding it in Sent yourself does not make the proof
`owner`. A letter older than the snapshot's window, and a direct message outside
the project's chats, never show: for those, `owner`, once the owner has said it.

**A real id on the wrong letter is refused** (vdm-comms 0.42.0). With a 0 the access
layer says who the send went to, on a second line, and that is compared with the
letter's `to:`. It refuses only when every item of `to:` could be read and none is
among them. An address goes against addresses. A word, the slug of a profile or
what names one profile, goes against the people of a direct message or, by the
addresses in the profile, against those of a mail. A handle goes against a handle.
Anything out of reach is "cannot tell", not a refusal: no `to:`, a group or chat by
name, a word naming no profile or several, a profile with no address, a letter
known only by a reply to it, whose line names who answered. One in common is enough,
because the owner changes recipients in the client; of the 3 real letters that
could be compared on 2026-11-04 all agreed in full, too few to justify anything
stricter.

The guard keys off the **path shape**, not a list of track prefixes. The field
version matched one prefix, and by the time anyone measured it that repository
had grown two more: nineteen letters sat outside the guard, and nothing said
so — a narrowed guard looks exactly like a quiet one.

A new draft that passes gets the checklist of `/vdm-comms:letters` as context —
the skill's short form, at the moment of writing; never a block.

### Every version of a letter is kept

After the send, the file in `comms/` is rewritten to the text that left. Git sees
only commits, and the harness deletes its transcripts after about a month. So
the draft the owner saw, and each edit of it, would be lost. The plugin keeps
every text the letter has, as it is written:

- before a Write, Edit or MultiEdit — the file as it lies on disk, so an edit
  made in an editor becomes a version of its own;
- after the write;
- before a shell command, each letter it names by path — so an editor edit
  just before it stays a version of its own;
- after a shell command that names a letter — every `*/comms/*-out.md` that
  differs from HEAD or is not committed, and each letter the command names,
  inside a git work tree or not.

Each version names the session it was kept in. `after Write`, `after Edit` and
`after Bash` — that session wrote the text; `before …` — it found the text there,
written by someone else, the owner in an editor included; `found after Bash` —
either: a script of its own wrote it (the scaffold does), or it was there.

The same text twice is one version. Each version carries the owner's turn
that came before it: the version shows what changed, the turn shows what was
asked.

The versions lie outside the repository, in
`~/.claude/vdm/letter-versions/<project>/<letter>/snap/` (`$VDM_LETTER_VERSIONS_ROOT`
overrides it), and nothing is committed. A letter under a temporary directory
is a test's fixture and is not kept there; a test that wants versions sets
`$VDM_LETTER_VERSIONS_ROOT` to a store of its own. A letter renamed or moved keeps its
history: the date in the name is the day of the send, and the first version
under the new name points to the old one.

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-versions.py" list <letter.md>    # every version, oldest first, and its session
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-versions.py" diff <letter.md>    # what each changed, after which turn
```

Exit 1 — no versions kept; exit 3 — their folder cannot be reached (its volume is not
up), so whether any were kept is not known.

A letter the owner edited in the mail client and sent is covered the usual
way: bringing the copy to the text in Sent is a write, so it is the last
version, and the last step of `diff` is what the owner changed there.

Not seen: a script that writes a letter without naming its path, outside a git
work tree; a mail draft made through the access layer with no file — write the
draft into `comms/` first (*The letter file is the record*). If a version could
not be saved, the hook says so. Nothing is ever blocked.

The access layer keeps the texts of the mail drafts it made, with a file or without
(echelon: `drafts versions <project> --json`). For a letter by mail with no versions
here the reader asks it and says what is there; exit 1 stays. What the owner changed is
its `edited` and `emphasis` (`added`, `removed`, `changed` — the words are the same),
not a line diff: a mail client re-wraps lines and writes bold as `*x*`. No `edited` is
"not checked", not "no edits"; `behind` names the machine whose data is late.

### Start a draft from the scaffold

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-new.py" --channel email --to <slug> --name '<how you address them>' --track <track> --subject '<subject>'
```

`--to` is the file-name slug, in latin letters as in `people/`; `--name` is what
the heading says. A non-latin `--to` is refused rather than turned into a
file name.

It writes `<track>/comms/<today>-<slug>-out.md` with the header this project's
`comms.letter-form` asks of that channel — `draft: true`, `drafted-by:`,
`channel:`, `to:` with the recipient's slug, an empty `goal:`, the subject line
and the separator where they are owed — and prints the path. Then write the goal and the text into that
file. Do not copy the header of a neighbouring letter instead: a neighbour shows
what someone once wrote, not what the project asks for, and the copy carries its
habits along. An existing file is never overwritten.

`drafted-by: <project>/<session id>` is the session that started the draft: the
project by its intercom name, the id whole — the name of its transcript. Run by a
person or under a harness that names no session, the letter has no such line. It
is never edited and stays after the send; it is not part of the text that goes
out. It says who started the draft, not who wrote what is in it now: the owner
and other sessions edit the file, and that is in the kept versions. A draft made
with Write, past the scaffold, has no field and is not asked for one: its first
version (`after Write`) names the session. How a text is attributed —
`/vdm-comms:letters` § 7.

`initiative: <YYYY-MM-DD> — <why we write>` marks a letter **the owner did not ask for**: the
session proposes it, and the owner decides whether it goes at all, not only when. `--initiative
'<why>'` writes it, with today's date; without the flag the header has no such line.

- **What counts is whether the owner asked for this letter**, not what led to it. "Write to her",
  "thank him", "answer that" are a request — no field. A question, a worry or a remark of the
  owner's that gave you the idea ("did anyone order them?") is not: the field is there, and the
  remark is quoted as the reason. Nor is a question from the other side: they wait for an answer,
  but the owner has not said there will be one.
- **The reason is required once the field is there**: empty, or a date alone, it is an error of the
  linter, in drafts only. No field is never a finding.
- It says how the letter began, so it stays as written once the owner agrees and after the send.
  Like `drafted-by:`, it is not part of the text that goes out.
- `pending` shows such a draft apart, with the reason: "send or withdraw".

The empty `goal:` is deliberate: the goal is the one thing a scaffold cannot
know, and in a project that switched on the `goal` element the linter reminds
you of it at the first edit.

**A short reply is one call.** When the text is already known — «Thanks,
received», a date confirmed — give it to the scaffold with the goal, and the
letter is written whole, with nothing left to edit by hand:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-new.py" --channel email --to <slug> --track <track> --subject 'RE: <subject of the thread>' --goal '<what changes once it is read>' --text '<the text>'
```

- `--text` is the text itself, for one line; `--body <file>` takes several
  paragraphs from a file as they stand, and `--body -` from stdin. Free text
  goes in single quotes: in double ones the shell eats `$145` before the script
  starts. One with an apostrophe goes through `--body`, or as `'\''`;
- `--cc <slug or address>`, once per copy, puts `cc:` into the frontmatter;
- the text goes below a separator whether or not the project's form asks for
  one: without it the heading and the subject line would be sent as text;
- the linter reads the file in the same call, and its verdict is printed under
  the path. Exit `3` means the file is written and the form still owes
  something — the lines above it say what; `0` means it is ready to be shown.

The checks before the draft is shown are the same as for any letter: the
checklist the call prints, and what `people/` says about the recipient.

### The letter file is the record

The file in `comms/` is the one place that says what was written, to whom, and
whether it left. Everything else that mentions a letter points at it.

- **The file first, then the chat.** A text that goes out is written into its
  file before the owner sees it, and the chat shows that file — its text or a
  link. The checks run at the write: a draft that lives only in the chat gets
  none of them, and the owner's edits have nowhere to land.
- **An answer you propose is a letter too.** "We could reply …, shall I draft it?" with the text
  quoted in the chat leaves nothing on disk: write the file, with `initiative:` (*Start a draft from
  the scaffold*), and give the chat its path and the reason. The owner's "no" withdraws it, as below.
- **Every edit goes into the file.** Sent with changes — by the owner in the
  mail client, after a review — the file is first brought to what went out, and
  only then marked `sent:`. What the recipient read is what the file says.
- **So does an edit the owner made in the mail client and has not sent**, before
  any new version: the file's text becomes their copy's (echelon: `mail_drafts` →
  `owner_copies[].text`), then what was agreed since goes on top. Emphasis is
  carried sign for sign — the copy comes in the file's own markup, `**bold**`,
  `*italic*`. With `unformatted` beside it, or from any plain text of a mail, `*x*`
  is either: ask the owner which, do not guess. `sent:` and `sent-proof:` come
  after this step, not in its place. The report — `/vdm-comms:letters` § 9.
- **The state is read from the file**: `draft:`, `sent:`. A pending item, a
  ledger line or a row in the track's index carries a link to the letter, never
  a copy of its state.
- **A letter lies in the `comms/` of the track it is about**, not where the
  thread began; a `track:` in its frontmatter, where the project writes one,
  names the same track. Correspondence with other agents may keep a folder of
  its own: there the folder is the channel, not the subject.
- **The date in the name is the day of the send.** The scaffold names a draft by
  the day it was started; a draft sent on another day is renamed in the step
  that sets `sent:`, together with the links to it.
- **A reply names what it answers**: a `> In reply to:` line in the service
  header (`> Ответ на:`) or `reply-to:` in the frontmatter, with a link to the
  previous letter; a letter that opens a subject names its context instead
  (`> Context:`, `> Контекст:`). The chain then reads back to its first request.
- **The heading says the direction**: `# → <name>` going out — the scaffold
  writes it — and `# ← <name>` coming in.
- **Where the track's `index.md` keeps a table of its correspondence**, the
  letter gets its row in the same step: the date, a link, one line of what it is
  about.
- **A withdrawn draft is deleted**, not left in `comms/`, where it would count as
  waiting to be sent. The track's notes say why it was withdrawn and where its
  obligations went.
- **The letter is a means; the matter is its own item.** Rewriting a letter does
  not close or merge the pending item it serves, and the letter's service header
  says how and why it changed.

### The form of a draft, per channel

A letter says which channel it goes out through — `channel:` in its frontmatter
(`email`, `telegram`, `express`, `intercom`, `sms`, …). The channel decides the
form: an email needs a subject line, a chat message does not. **When a text has an
outside reader, declare its channel as you create the draft** — that is the one
moment it is known, and without it no tool can tell a letter from a note.

The value is read by its first word, lowercase: `SMS (to the parents)` is `sms`,
`eXpress` is `express`. Write whatever note you need after the first word.

What each channel requires is the project's own, in `comms.letter-form`:

```json
{ "comms": { "letter-form": { "*": ["channel", "separator"], "email": ["subject"] } } }
```

| Element | What the draft must have |
|---|---|
| `channel` | a `channel:` in the frontmatter |
| `subject` | a `**Subject**: …` line (or `**Тема**:`) **on its own line**, between the `>` service header and the separator — not inside the `>` quote, where it is neither seen nor copied with the letter |
| `separator` | a `---` line after the service header, and the text to send after it — everything below the line is pasted as it stands, so it carries no quote marks, bold or other markup the channel will not show |
| `goal` | a non-empty `goal:` in the frontmatter: what should change once the letter is answered. Any YAML form — a multi-line block is read as text. If it does not fit in one sentence, the letter is not ready yet |
| `known` | when the text below the separator asks a question: a `**What we know**` (or `**Знаем сами**`) line above the separator — what the sources already hold on the subject, where it came from, and what they cannot show. A **warning**, not a failure: a question mark is a loose sign |
| `recipients` | a recipients line before the separator — `**To:** … · **Cc:** … · **Bcc:** …` (or `**Кому:** … · **копия:** … · **скрытая копия:** …`; the colon inside the bold or after it) — **with the blind-copy segment**, `—` when nobody: whoever saw the subject earlier and needs no part in what follows is in BCC of the first answer (`letters` § 5), and the segment shows that was decided. The scaffold writes the line with every segment `—` |
| `rests-on` | a `**Rests on:**` line above the separator (`**Держится на:**`; a `**Проверка**` / `**Check**` block counts): the claim the reader will act on — what we saw ourselves; what we would see were it false. A **warning** when it is missing or empty, and when it holds a word of a guess — «вывод», «похоже», "probably", "assume", "not checked": check the claim, or turn it back into a question (`letters` § 15). The scaffold writes the line empty |
| `reviewed` | a `reviewed:` in the frontmatter — the date and what was done with the second reader's remarks (`2026-12-21 — 3 remarks: 2 applied, 1 rejected, why`), or `skip — why`; `false` is no review. A **warning**: the draft is written before it is reviewed, and the warning comes back at every write until the trace is there (`letters` § 15). The scaffold writes the field empty |

`*` applies to every draft, including one that declares no channel yet; a
channel's own list adds to it. The default is only `{"email": ["subject"]}` —
the one thing true of every email in every repository. A separator is a
project's convention and is opted into.

Several messages into one channel from one file go below the separator under
their own headings, `## Message 1`, `## Message 2`: a heading marks where one
message ends and is not pasted.

A draft for another agent (`channel: intercom`) goes out with `intercom send
--body <file>`, which takes the text below the separator and leaves the
frontmatter and the header in the kept copy (vdm 2.45.1 and later).

Checked **only for drafts** (`draft: true` or `sent: false`, no `sent:` date). A letter already sent is
history: fitting it to a form written later would falsify the record. Each
missing element comes back as feedback right after the write.

### One paragraph, one line

A paragraph wrapped at ~100 columns looks right in the editor — the Markdown
renderer joins its lines — and arrives broken mid-sentence in mail, SMS, a chat
or a CMS field, which keep every line break. So a draft that declares its
channel is checked for hard-wrapped paragraphs in the text it sends (after the
separator, or the whole body when there is none), on **every channel except
those whose receiver renders Markdown**: `comms.markdown-channels`, default
`["intercom", "gitlab"]`. A channel joins the list on a render of the live
receiver, not on memory: GitLab's own Markdown endpoint joined the lines, while
mail, a chat and a Jira comment showed the break (2026-10-14). A project adds its
own the same way (`["wiki"]`), and the list is added to the default. Not an
element of `letter-form`: it is on without being listed. The channel is declared
by a file, not by a section: a text to paste that sits inside a larger document
is not checked, so give it its own draft with `channel:`.

The finding names the lines and the command that joins exactly this file:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-unwrap.py" --fix <draft.md>
```

It joins each paragraph into one line and writes only when the words and the
structure are as they were — the same headings, list items, `[x]` and `label:`
lines; otherwise it writes nothing and names the lines to join by hand.
Detection keeps quiet about lines that end where their author meant them to: a
heading, a `[x]` line, `label: value`, an identifier opening the line, a line
ending with a link, a colon or an arrow.

### Markup the channel does not show

A draft is written in Markdown and arrives as typed wherever the channel does not
render it. So the text it sends — the same cut — is checked against what its
channel shows:

| `channel:` | Shown | A finding |
|---|---|---|
| `email`, `mail` | `**bold**`, `*italics*`, `[text](https://…)`, `==highlight==`, a paired `<span>` / `<mark>` with a colour; a `<!-- comment -->` and a block id `^id` are dropped on the way | a `#` heading, backquotes, a link to a file, `mailto:` or an address with brackets, a wikilink, `__…__`, `~~…~~`, a table, any other tag |
| `telegram`, `sms` | nothing | any markup |
| `zulip` | Markdown | `__…__` |

What a channel shows is known from the access layer, which builds the mail and
sends the messages; mail sent past it may show less. A channel not in the table
is not judged, and neither is one in `comms.markdown-channels`. The finding names
the lines and what to write instead. `## Message 1` in a messenger's draft is the
mark of a message's end and stays. In a draft with no `---` line the header it opens
with (`# →`, the `>` block, the subject and recipients lines) is not judged.

### Who it speaks to, and who "we" is

Two warnings on a draft that declares its channel (`intercom` aside), both about the text below the separator:

- **a mail that opens with one name, speaks to nobody else by name and holds more people in `to:`** — To is whoever the
  text asks, the rest are in copy (`letters` § 5). `asks:` in the frontmatter silences it: `asks: none — <why>` when To is
  wider on purpose;
- **«от нас … вопрос / просьба», «мы … проверили / не нашли», «мы бы»** — who is "we" (`letters` § 6)? Write «я», «от меня»,
  or name the group above the separator: `**«Мы» — это:** <who, as the reader will take it>`. Any other «мы» is not
  judged: a system's, a team's or a family's is lawful.

### Outgoing text outside comms/

A file anywhere that declares `channel:` and a draft marker is an outgoing draft
by its own word, and its form is checked wherever it lives. But the draft guard
and `pending` look only in `comms/`, so outside it the draft is not tracked —
the linter says so at the write. Move the text to
`<track>/comms/<date>-<slug>-out.md`, and keep the working notes where they were,
with a link.

### Incoming mail: the letter, not the .eml

A letter that arrived goes into the repository as what was read, not as the raw
mail file:

- the text of the letter or the thread → `comms/<date>-<slug>-in.md` of the track
  the letter is about, dated by the letter itself, not by the day it was filed,
  under the heading `# ← <name>`;
- the attachments that matter → extracted from the `.eml` into
  `comms/attachments/` — the documents and screenshots under discussion, not the
  logos from signatures;
- the `.eml` itself stays where it is (`~/Downloads`, the mail system). Read it
  there — python's `email` module parses it.

The text is kept as it was read: the sender's words, quotes and terms as they
stand at the source. A comment of ours goes beside it, marked as ours, never into
the text.

**A letter from another agent** is filed by the scaffold, so that nothing is
retyped:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-new.py" --in <letter in the intercom store> --track <track>
```

It writes `<track>/comms/<date>-<slug>-in.md` — the letter's own date on this
machine's calendar, a `# ← <sender>` heading, one service line — and below them the
body byte for byte, compared after the write; `--dir <folder>` instead of
`--track` for a project that keeps agents' letters in a folder of their own. The
store's envelope and banner stay out, an existing file is never overwritten, and
the original stays in the store (`/vdm:intercom chain <slug>` finds it). Two
projects kept such copies, one with a script of its own, one by hand; a letter not
filed there read later as "they never answered".

Why: the text is already in the `.md`; the `.eml` duplicates it in size (27 files,
22 MB in one repository, synced to three devices), in CRLF noise, and in
personal data from signatures that the `.md` never carried.

A `PreToolUse` guard refuses a raw `.eml` into `comms/` or the meetings tree — a
`Write`, and a `cp`/`mv`/`rsync`/`ditto`/`install`/`ln`/`scp`/`tee`,
`curl -o`/`wget -O` or `>` in Bash, following `cd` along the chain. Removing one
(`git rm`) is never blocked. Two limits, stated rather than hidden: it watches
only the plugin's territory — an `.eml` fixture in a code repository is
legitimate and is left alone, and so is one put anywhere else — and it reads a
Bash command by name, so a script that writes the file itself is not seen.

### Attaching files to an outgoing letter

A letter that goes out with attachments lists them **in its body, before the
letter text**, as a section of checkboxes — one per file, each a link to the file
itself:

```markdown
## 📎 Attach before sending

- [ ] [The name the file goes out under.pdf](attachments/<file>) — what it is, why the recipient needs it, and why now
```

- one `- [ ]` per file, and **the first link of the item is the file**. A
  second link in the same item — the note a sheet was made from — is context
  and attaches nothing; a file that should go out gets an item of its own;
- a markdown link is relative to the letter and clickable. A wikilink is looked
  up from the letter's folder, then from the project root — as written, then
  with `.md` added, the way Obsidian writes a note. It is not searched for by
  bare name across the tree: write the path;
- the link leads to a file. A folder is not something a letter attaches;
- the section stands above the separator, before the text. Below the separator
  lies what goes out: a `📎` heading there is an error, and its items attach
  nothing;
- a link outward is a web address, `http` or `https`; any other scheme
  (`file:`) is an error;
- the file is the project's own. A link that leaves the project — by `..`, or
  through a link inside it that leads out — attaches nothing and is an error:
  copy the file in next to the letter;
- the file lies where its subject lives — a meeting's handout in the meeting's
  folder — and in `attachments/` beside the letter when it has no other home;
- the line says what the file is and why it goes **now** — e.g. «the recipient is
  new to the thread, and attachments of the earlier letter do not carry over to a
  reply»;
- the letter text itself says the file is attached;
- the heading is in the project's language (`## 📎 Приложить при отправке`); the
  📎 is what marks the section;
- when you report the finished draft in chat, give the same files as `file://`
  links, so they open in one click.

**The 📎 section is where a letter's attachments are read from** — by the
person sending it and by the tool that builds the draft alike
(`comms-letter.py`, below). `attachments:` in the frontmatter is optional: empty
or absent it says nothing; with files in it, it names the same files as the
section, compared by where each path leads (written from the project root or
from the letter's folder). Two lists that differ are an error, not a choice
between them: a letter once went to be sent with two files in the frontmatter
and one in the section, and nothing compared them.

**Why not the frontmatter alone, and why not a path in backticks.** A letter is
sent by a person, by hand, looking at the file in their editor, and nobody reads
the frontmatter while sending. A path in backticks does not click and blends
into the header. Both were tried on a live letter, and the attachment got lost
while the text already said "attached".

The linter holds this for a letter not yet sent (`*/comms/*-out.md` without
`sent:`), once the letter itself says it attaches something: `attachments:` in
the frontmatter without a `📎` section, a section without checkboxes, an item
that is not a link, a first link that leads to no file, to a folder or out of
the project, or an
`attachments:` that names other files than the section — each comes back as
feedback right after the write. A letter that attaches nothing is never asked
about attachments.

### Reading a letter's file: `comms-letter.py --json`

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/comms-letter.py" --json <letter.md> --project-root <project root>
```

One reading of a letter's file for every tool that needs it — the linter takes
the same one. It exists so that the forms a project's letters take are read by
the plugin that sets them, and not by each caller its own way: the access layer
looked for the subject in the frontmatter, where two HQs of three do not write
it, and built its draft from `attachments:` while the sender looked at 📎.

| Key | What it holds |
|---|---|
| `file` | the letter, from the project root |
| `channel` | `channel:` by its first word, lowercase; `null` when undeclared |
| `draft`, `sent` | whether the letter says it has not gone out; `sent:` as written |
| `subject` | `subject:` of the frontmatter, else the `**Subject**:` / `**Тема**:` line above the separator |
| `to`, `cc`, `bcc` | the frontmatter's `to:` (`person:` where there is no `to:`), `cc:`, `bcc:` — a list of `{written, slug, address, addresses, profile}`. A value is a slug of `people/`, a wikilink to a profile, an address, or a name with an address. `addresses` is every mail address known — the value's own, or the profile's `identity.email`, else its top-level `email:`; `address` is the one address and `null` when there is none or several; `profile` is `null` when the people directory holds no `<slug>.md` |
| `recipients_line` | `{to, cc, bcc}` — the segments of the body's `**To:** … · **Cc:** …` line as written, `null` for a dash. Never resolved: that line is written for a person |
| `separator`, `text` | whether the body has a separator, and what goes out: below the first separator to the end of the file — the same cut the wrapped-paragraph check and `intercom send --body` make; without a separator, the whole body |
| `attachments` | the files of the 📎 section, the first link of each item: `[{path, name, checked}]`, `path` from the project root, `name` the link's text |
| `attachment_links` | the 📎 items that are a URL: `[{url, name, checked}]` |
| `problems` | what the letter says in two places differently or leaves unfit to send |
| `notes` | what a caller may want to know and what stops nothing |

Exit `0` — read, no problems. Exit `1` — read, and `problems` is not empty: a
subject that differs between the frontmatter and the line, a recipient named
only in the line, the two attachment lists apart, a 📎 item with no file behind
it, a body with service lines and no separator, a scaffold's placeholder for a
text. The JSON is printed all the same. Exit `2` — not a letter's file: nothing
on stdout, the reason on stderr.

**Recipients are read from the frontmatter.** The line of the body says who the
letter goes to in the words a person uses — a surname, «the adults on the
trip» — and cannot be turned into an address. So `to:`, `cc:` and `bcc:` in the
frontmatter are where a recipient is written for a tool, and a role the line
fills and the frontmatter lacks is a problem, not a silent loss of the copy.

**The JSON is a contract.** Other tools read it — echelon builds a mail draft
from it — so a key is added freely, while a key renamed, dropped or given another
meaning is announced to its readers first. Read it by key and skip the keys you
do not know. The key sets are held by the plugin's tests.

### Writing to a colleague who helps voluntarily

Someone from a neighbouring team who helps because they want to is asked, not
assigned: «your experience would help a lot here», «could you please…» — not
«this is your task from here», not «this is your field». Do not tell them where
their zone is; they chose to step into it.

## Onboarding a repository that already has meetings

1. Run `"${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh" --all` and read the output
   **before changing anything**. Expect warnings; they are the diff between
   this floor and the project's own habits.
2. Fill in `comms.track-roots` and `comms.series` from what the repository
   actually contains — not from what its README says it contains. The two
   diverge; that is why the membership check exists.
3. Fix errors one file at a time. Warnings are a conversation with the user,
   not a task list: `type: meeting-agenda` on a role file may be a drift worth
   converging, or a convention worth keeping.
4. The generated layer is a separate step — see `/vdm-comms:index`.

## When the linter cannot run

A blocking hook that cannot run says `NOT CHECKED` and blocks, rather than
returning silence. "The check failed" and "the check did not run" are
different events, and only the first one is what a clean exit means. If you
see it: the linter needs `python3` (standard library only — this plugin brings
no third-party dependencies). Do not work around it by writing the file
another way.

## Integration

| Other skill | Interaction |
|-------------|-------------|
| `/vdm-comms:index` | rebuilds the registry, the series lists and the track pointers |
| `/vdm:crystal-bud` | a contract divergence worth deciding later is a побег, not a silent edit |
| `/vdm:changelog` | record a contract change in the project's own changelog |
