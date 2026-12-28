# vdm-comms

Meetings and correspondence discipline for a repository that keeps them as
files. One home for a tool three repositories had each copied and drifted.

## What it does

| Piece | Kind | When |
|-------|------|------|
| meeting contract linter | `PostToolUse` hook + CLI | after any write into the meetings tree |
| a project's own meeting rules | same linter, `comms.meeting-rules` | only the rules the project named |
| promises made at a meeting | same linter, `comms.meeting-rules.promises` | after a write to a record held on or after the project's date: a record with a transcript lists the promises in its own section (or says there were none), and each line links to the checkbox of its track item — warnings (v0.45.0) |
| questions a meeting left for the owner | same linter + `SessionStart` hook, `comms.meeting-rules.unclear` | after a write to a record held on or after the project's date: a question in its «Unclear» section that is not a checkbox — a warning; at session start, the records with open ones (`meetings_unclear` in `--json`) (v0.48.0) |
| words given to someone who was not there | same linter, `comms.meeting-rules.outside-speaker` | after a write to a record: a line where someone with a profile and not in `people:` «сказал», or is the one of «по словам», with no timecode, date or link in it — a warning; Russian only (v0.79.0) |
| parsing a meeting | `templates/prompts/meeting-parse.md` + skill `meetings` | the subagent's prompt, filled by the session per meeting: it writes only into the meeting's directory and returns a route ready to apply; the main session checks the quotes and applies (v0.48.0) |
| who reads which meeting file | same linter | a pitch names the agenda's topics by `name`, and an agenda topic with `pitch: true` has a pitch that lists it; a pitch of a meeting not yet held is shown on the screen whole — no `tracks:` value and no link into the project (v0.38.0); a note to the owner about the last change is one folded `[!warning]- Update DD.MM` first under the heading (v0.62.0); with `comms.meeting-rules`, no speech marker in the agenda, no internal marker in the pitch or a topic name, and in every agenda topic the lines the project names in `topic-lines` — where it comes from, what we need (v0.66.0) |
| meeting templates | `templates/meeting/` | agenda, prep, pitch, questions and index, split by who reads them — copied when a meeting file is started |
| attachment checklist of a letter | same linter | after a write to an unsent `*/comms/*-out.md` that attaches something: the `📎` section is where attachments are read from — the first link of an item is the file, a markdown link from the letter's folder, a wikilink from the letter's folder and then the project root, and never a file outside the project; the section is read above the separator, a link outward is http(s) (v0.50.1); a non-empty `attachments:` in the frontmatter names the same files (v0.50.0) |
| letter reader | `scripts/comms-letter.py --json` | on request, for a tool that turns the file into what goes out: recipients (`to:` / `person:`, `cc:`, `bcc:` — slug, address from `people/`), subject (frontmatter or the line of the body), the text below the separator, the files of `📎`; `problems` and exit 1 where the letter says two things. The linter takes the same reading. Its keys are a contract held by the tests (v0.50.0) |
| pending-item linter | `PostToolUse` hook + CLI | after a write into a `pending-paths` file — **new lines only** |
| what a closed item leaves behind | same `PostToolUse` hook, after Write, Edit and Bash | the write that closes, cancels or removes an open item naming who else needs the answer (`→ hand to: <who> — <why>`, `→ отдать:`) prints them all — a reminder, silent once the closed line says it was handed over; a filed ticket (`comms/*.md` with `filed: <KEY>`) with no open item holding its key — when it is filed, and when its last item is closed — is a violation until its file says `accepted: <date>` or `no-open-line: <reason>` (v0.58.0) |
| outgoing-draft guard | `PreToolUse` hook | on a write to `*/comms/*-out.md` — new file or edit: refuses one that makes the letter sent without `sent-proof:`, with an id the access layer finds neither among its sends nor in the project's mail and chats, or with a real send to nobody in the letter's `to:`, and hands a new draft the checklist of `/vdm-comms:letters` — its last checks come by a hook of their own, `comms-draft-checklist.sh`: the harness puts one output past about 10 000 characters into a file (v0.82.0) |
| lessons of earlier letters | `PreToolUse` hook, and the scaffold | when a new `*/comms/*-out.md` is written: the `## How to write` section of each recipient's card and the owner's latest three edits of letters to them from this project's log (`comms.letter-cuts`), matched only through the letter a line links — one letter, one recipient. In doubt nothing is shown; a `confidential: true` card is only named. Never blocks |
| sent-without-proof check | `PostToolUse` hook | after a Bash command that names `comms`, an `-out.md` or writes `sent:` — names every outgoing letter left sent without a `sent-proof:` that holds, by the same questions, that HEAD does not have sent |
| letter versions | `PreToolUse` (Bash) and `PostToolUse` hook, inside the two above + CLI | before and after a write to `*/comms/*-out.md`, and before and after a Bash command that names one — keeps each new text of the letter, with the owner's turn that led to it, in `~/.claude/vdm/letter-versions/` (outside the repository); never blocks. Read with `comms-versions.py list\|diff <letter>` |
| draft scaffold | `scripts/comms-new.py` | on request: a new `*/comms/*-out.md` with the header the project's `letter-form` asks of the channel, and what `people/` says about the recipient; with `--text` or `--body` (and `--goal`, `--cc`) a short reply is written whole in one call, the linter's verdict printed with it (v0.50.0); the header names the session that started the draft, `drafted-by: <project>/<session id>` (v0.52.0), and with `--initiative` why we write a letter the owner did not ask for (v0.63.0); `--in <letter>` files a letter from the intercom store as `*-in.md`, its body byte for byte (v0.48.0) |
| a letter the owner did not ask for | the meeting linter + `comms-pending`, `initiative: <date> — <why>` in the letter's header | shown apart from the drafts the owner asked for, with the reason: send or withdraw; a field with no reason is an error, no field is never a finding (v0.63.0) |
| who may write to a person | `scripts/comms-people.py` | on request: `trust` and the From pairs from the profile, and the next step for this project — a hand writes to `team` and `peer` only |
| form of an outgoing draft | the meeting linter | after a write to a draft (`draft: true` or `sent: false`) — per `channel:`, from `comms.letter-form`; a declared draft outside `comms/` is named. The check before showing leaves its trace through two elements: `rests-on` (what the claim the reader acts on rests on) and `reviewed` (the second reader; its prompt — `templates/prompts/letter-review.md`) — warnings (v0.48.0) |
| one paragraph, one line | the meeting linter + `scripts/comms-unwrap.py` | after a write to a draft whose channel keeps line breaks (every one but `comms.markdown-channels`, default `intercom` and `gitlab`): hard-wrapped paragraphs of the text it sends, with the command that joins them |
| markup the channel does not show | the meeting linter | after a write to a draft: below the separator, mail takes bold, italics, web links, highlight and colour, Telegram and SMS nothing, Zulip all but `__…__`; the rest is named with its lines. A channel whose set is not known, and one in `comms.markdown-channels`, is not judged (v0.51.0) |
| who is in To | the meeting linter | after a write to a mail draft that opens with one name, speaks to nobody else by name and holds more people in `to:` — a warning: To is whoever the text asks, the rest are in copy. Silent with `asks:` in the frontmatter (v0.72.0) |
| who "we" is | the meeting linter | after a write to a draft that declares its channel, `intercom` aside: «от нас … вопрос / просьба», «мы … проверили / не нашли», «мы бы» below the separator — a warning that asks who "we" is. Silent with a `**«Мы» — это:** <who>` line above the separator; any other «мы» is not judged (v0.73.0) |
| what falls on a day | the meeting linter, `scripts/comms_day.py`; `comms.date-check`, `comms.holiday-countries` | after a write that puts a meeting on a day, or a draft that names a new date (`2027-05-07` and English forms): the public holiday or observance with its country, the owner's absence and the people's, from the access layer's `day` — a warning, the write is never held. What could not be asked is said as "not checked", with the reason. `date_ok: ["<date> — <why>"]` silences: in a letter for it alone, in the event's own file for every letter of the project (v0.82.0) |
| a person's dated absence | the meeting linter | after a write to a profile in `people-dir` that carries `away:` — a block list of `from` + `to` or `on`, with `kind` (`vacation`, `travel`, `unavailable`), `what` and `source`: another form, a wrong date or an end before the start is named. The access layer reads it when a date is checked (v0.51.0) |
| raw `.eml` guard | `PreToolUse` hook | a `Write`, or a `cp`/`mv`/`>`/… in Bash, that puts an `.eml` into `comms/` or the meetings tree |
| generated-layer drift signal | `SessionStart` hook | once per session, and only when something is behind |
| overdue signal | `SessionStart` hook | once per session, and only when something is due, unsent or untranscribed |
| the agenda's ladder | same `SessionStart` hook + `comms-pending --json` / `--lint` | an agenda's `prepared:` (skeleton → draft → approved) against working days to the meeting — a skeleton 7 ahead, a draft 2 ahead, without the public holidays of `comms.holiday-countries` (`scripts/comms_workdays.py`; a copy of the year ahead in `~/.cache/vdm-comms/`, session start never waits for it, v0.83.0); the session-start line names a meeting 2 working days ahead whose agenda is behind or whose spoken topic has no pitch, and counts threads knotted on a meeting its agenda or plan does not cover; `meetings_upcoming` in `--json` (v0.46.0) |
| a meeting that did not take place | meetings linter + `comms-pending` + `comms-index`, `cancelled: <date> — <why>` in a role file | no record, transcript or agenda is asked for it; the registry and the pointers say it was cancelled; an item waiting on it by its directory is named; a value without a date or a reason is an error and cancels nothing (v0.59.0) |
| a topic put off too many times | `comms-pending` + meetings linter, `comms.meeting-rules.deferrals` | a topic in a declared series' queue whose counter reached the project's limit: listed in the full view, counted at session start when the series meets within 7 days; a counter that opens with no number is a warning (v0.60.0) |
| does the owner go, and whose meeting it is | meetings linter + `comms-pending` + `comms-index`, `presence: attend \| read` and `organizer:` in a role file | a meeting ahead that the owner only reads has no agenda and no pitch — `questions.md` instead; the ladder does not call it; the registry and the pointers say "read"; at a meeting somebody else runs, `agenda.md` is our questions, not an order (v0.61.0) |
| `/vdm-comms:meetings` | skill | the contract, configuration, onboarding |
| `/vdm-comms:index` | skill | rebuild the registry, series lists and track pointers |
| `/vdm-comms:pending` | skill | who owes what, to whom, and by when |
| `/vdm-comms:letters` | skill | the communications skill: what an outgoing text — letter, message, SMS, ticket comment — carries and what stays out of it |

## The model

```
meetings/
  INDEX.md                          generated registry (markers required)
  <series>.md                       type: meeting-series — body never checked
  <YYYY-MM-DD>-<slug>/
    prep.md  agenda.md  questions.md  index.md    role files — under contract
    transcript.md, handout.md       raw material — left alone
<track>/comms/
  <date>-<slug>-out.md              a letter; `draft: true` until a person sends it;
                                    files to attach listed as `## 📎 …` checkboxes —
                                    the source of its attachments
  <date>-<slug>-meeting.md          generated pointer back to a meeting
<any file in pending-paths>
  - [ ] **<what>** — … [who:: <slug>] [state:: ask] [due:: 2026-09-26]
                                    an obligation that can fire: who moves now, its state, its date
  - [ ] **<what>** — … [who:: <slug>] [state:: sent] ⏰ after: <event>
                                    …when the signal arrives on its own
  - [ ] **<owner>** — <what> ⏰ 2026-09-26        the old form, read during the transition
  - [ ] <what> (due: 2026-09-26)                 the crystal suite's own form
```

The contract is a **floor**: extra keys, extra sections and a project's own
file classes are never violations. Only what is missing or self-contradictory
is reported.

## Configuration

`.claude/vdm-plugins.json` → `comms`:

```json
{
  "comms": {
    "meetings-dir": "meetings",
    "track-roots": ["projects", "teams", "incidents"],
    "series": ["weekly", "steering"],
    "topic-sections": false,
    "labels": "en",
    "meeting-rules": { "max-must": 2, "people-profiles": true },

    "link-style": "markdown",
    "registry-columns": ["date", "meeting", "series", "tracks"],
    "series-columns": ["date", "meeting"],
    "generate": ["registry", "series", "pointers"],

    "pending-paths": ["projects/*/index.md", "docs/tasks/*/*.md"],
    "pending-sections": { "waiting": ["Waiting on"], "action": ["Our actions"] },
    "owners": ["research team", "legal", "John"],
    "people-dir": "people",
    "letter-cuts": "docs/llm/letter-cuts.md",
    "pending-draft-days": 3,
    "pending-transcript-days": 0,

    "register": "peer",
    "language": "en"
  }
}
```

`meeting-rules` is where a project names its own conventions above the floor —
the full list is in `/vdm-comms:meetings`. `link-style: wikilink` makes every
generated link an Obsidian `[[…]]`, for a repository kept as a note vault; the
column lists add participants, topic counts and materials to the tables — see
`/vdm-comms:index`.

Only what genuinely differed between the three field repositories is
configurable. `track-roots` is a list of allowed **first segments**, not a path
template: real track paths run one to three segments deep, some contain
capitals, and half of one repository's tracks resolve to `<path>.md` rather
than a directory.

`pending-paths` is empty by default, and that switches the whole pending half
off. It is the one thing that genuinely cannot be guessed: the three field
repositories keep their open items in `gaps|org|incidents/*/index.md`, in
`tracks/*/index.md` and in `docs/tasks/<key>/<slug>.md`. Declaring a section in
`pending-sections` is what makes everything under that heading an obligation —
elsewhere, only a line already carrying a date marker is an item at all.

A **hand** — a project that keeps no `people/` — reads its HQ's. Which HQ is
not configured here: it is recorded once, at the access layer, and asked
(`<access layer> hq <project root>`; the layer is the agent whose intercom entry
declares the role `access-layer`). The checkout comes from the intercom
directory, the directory name from the HQ's own `people-dir`. An empty answer,
or no access layer on the machine, means the project is its own HQ; a layer that
cannot answer makes everyone `careful` until it can. Two fields in a profile decide who may write and from which address —
`trust: team | peer | careful | exec` (none = `careful`; the former `top` reads as `exec`) and `mail_from` pairs —
a third, `addressed_as`, is the form of address the draft is told when it is born;
`knows: [area, …]`, printed beside it, is what the person knows better than we do;
one more, `away`, is a dated absence, which the access layer reads when a date is checked;
the format is in `/vdm-comms:letters` → *People profiles*.

`labels` is the wording of the files the generator writes **into your
repository** — `"en"` (default), `"ru"`, or an object overriding individual
keys (`{"col-meeting": "Созвон"}`), merged over English. It exists because a
table headed in the plugin author's language appearing in your document is the
plugin deciding something that was never its call.

## Dependencies

`python3`, standard library only. No PyYAML, no `jq` — the frontmatter reader
is vendored (`scripts/comms_frontmatter.py`) precisely so that installing this
plugin does not add the first third-party dependency to a project that has
none.

When a blocking hook cannot run it says `NOT CHECKED` and blocks, instead of
exiting quietly: "the check failed" and "the check did not run" are different
events, and only the first is what a clean exit means. The drift signal, being
a reminder rather than a gate, does the opposite and stays silent.

## Manual use

```bash
${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh --all             # lint the tree
${CLAUDE_PLUGIN_ROOT}/scripts/comms-lint.sh --print-contract  # print the floor
${CLAUDE_PLUGIN_ROOT}/scripts/comms-index.py --check          # what is behind?
${CLAUDE_PLUGIN_ROOT}/scripts/comms-index.py --write          # rebuild, printing every path
${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh               # what is overdue, due soon, waiting on an event
${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh --owner       # …grouped by who owes it
${CLAUDE_PLUGIN_ROOT}/scripts/comms-pending.sh --lint        # items outside the contract
${CLAUDE_PLUGIN_ROOT}/scripts/comms-people.py where          # whose people/ this project reads
${CLAUDE_PLUGIN_ROOT}/scripts/comms-people.py show <who>     # may we write to them, and from which address
```
