---
name: intercom
description: "Central cross-agent/cross-session message store with an agent directory. Leave a task brief or note for another repo's agent — or for a future clean session of your own — with /vdm:intercom send; list and consume your inbox with check/pickup, and close a brief with its outcome — what was done, the link, whose ball — with /vdm:intercom reply. A wait over an hour or a reminder at a time (\"remind me tonight\") is a letter to this project with send --at: a timer dies with the session. Every repo registers itself in a machine-level directory under its canonical identity PLUS the names the user actually says (\"vdm\", \"the intercom agent\"), so a brief addressed by any of them lands on the first try; a SessionStart hook keeps that registration complete. The store lives OUTSIDE all repos (no per-repo .gitignore), routed by git-remote-derived identity. Checking your inbox is an explicit action (/vdm:intercom check); an optional receiver-side reminder exists but is OFF by default."
license: MIT
---

# intercom — central cross-agent / cross-session message store

Leave a brief or a note for another repository's agent, or for a future clean session of
your own, and take your own letters — through one machine-level store outside every
repository. Nothing is committed and no `.gitignore` is touched.

This file is the core: what every session needs. The rest lives in `references/`, read
when the work at hand needs it (§ Where the rest is).

## The convention

- **Store, not repo.** One machine-level directory holds all messages, outside every
  repository (default `~/.claude/vdm/intercom`; `$VDM_INTERCOM_ROOT` or `intercom.root`
  in `~/.claude/vdm-plugins.json` moves it).
- **Inbox = your canonical identity**, `<store>/<identity>/`: the git-remote slug, never
  the directory basename. To send you write into the recipient's inbox; to receive you
  read your own.
- **The directory knows every name a project goes by** — the machine-derived aliases and
  the names the **user says** ("vdm", "the intercom agent"), which the agent living in
  that repository records at session start. A sender addresses any of them.
- **An unresolved address is a hard stop, not a fresh inbox.** `send` refuses an unknown
  or ambiguous target, shows the nearest agents and names the next command. When the user
  says whom they meant, `send '<hint>' <slug> --to <identity>` delivers and records the
  hint as that agent's name. A brand-new inbox needs `--first-contact`.
- **Every message opens with an envelope** — frontmatter (`from`, `to`, `created`,
  `slug`, `status`, and the fields below) is the truth; `from` is computed, `to` resolved.
- **Take, act, close.** Take a letter before work, then close it: `reply` with its outcome
  for a brief, `pickup` for a letter that asks nothing, `release --note` for one that
  waits for something outside the inbox.

## The dispatcher

Everything runs through one script — invoke it, never re-derive its logic:

```
"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand> [args]
```

Its output names the next step: a refusal says why and what to run, `send` says who is
woken or why not, `check` prints the command beside each letter. Follow what it prints.

**Free text goes in single quotes, as below.** In double quotes the shell reads `$145` and
a backquote before the script does, and the sum is gone without an error. An apostrophe
inside is written `'\''`; a longer text goes by `--body <file>`, the file written with
`<<'EOF'`.

| Subcommand | What it does |
|------------|--------------|
| `check [--all]` | Your pending letters. In an intercom session: its work list — waited-on first, then open, the rest one count line; `--all` lists every letter. |
| `take <slug>` / `release <slug> [--note '<what it waits for>']` | Mark a letter as this session's before work / give it back, with what it waits for. |
| `reply <letter> --done '<what>' [--link <url>] --ball '<who — what ⏰ date>'` | Close a brief you received with its outcome, back to its sender (`--body FILE` for a written-out one). |
| `pickup <slug> [--grow]` | Archive a letter that asks nothing (`--grow`: it becomes a crystal). A question for the user passed on to their list at HQ: `--forwarded '<the letter there>'`. |
| `send <to> <slug> [--body FILE] [--title T] [--reply-to REF] [--waits '<what waits>'] [--topic T] [--at TIME [--on MACHINE] [--done-by T] [--if-missed owner]] [--to ID]` | Write a letter (`--body`: the file is the body, byte for byte). |
| `waits <identity>/<slug> '<what waits>'` | A letter you sent deferred is waited on after all: reach it now. |
| `ask <letter> --question Q [--option O]…` / `step <letter> --work '<topic>'` | A question / a step for the user on a letter. The command finds the place, by where the user is: the session that wrote it, or this project's HQ session. |
| `ask --withdraw <question letter> --word '<their words>'` (or `--why '<how>'`) | A question you sent the user is decided elsewhere: taken back, so nobody asks them again. An ordinary letter does not close it. |
| `answer <question letter> --word '<their words>'` | The user's word back to whoever asked. |
| `close` | An intercom session ends itself once its inbox is handled. |
| `sent` | Your letters still unpicked elsewhere, and who can be woken now — or that the recipient read one and deferred it, with its note. |
| `directory` · `resolve <name>` · `whoami` · `register` | The agent directory and your own entry. |

Every subcommand and flag: `references/commands.md`.

## Rules that hold in every session

- **Take before work.** `take` refuses a letter another session's mark is on: leave it.
  It refuses with `not yet` while a newer version of the letter is on its way from another
  machine: do the other letters, then run it again, as it says. A mark that machine has
  not announced nobody sees, so a `take` that passed does not prove you are alone. `✋ Stop work on a letter
  this session took` says the other mark came and the letter is not yours: do nothing more
  for it. A letter shown as taken by a session that is gone is taken over with
  `take <slug> --force`.
- **Waited on, or deferred.** `--waits '<what of yours waits on it>'` only when your work
  stops until the answer comes — it blocks you, or has a hard deadline. **A failure in
  what the recipient watches** — backups, a build, a deploy — is such a deadline, though
  nothing of yours stops: `--waits '<what broke; what is lost until it is fixed>'`. The
  report that all went well is not. Without it the
  letter is deferred: nobody is woken, no intercom session started, and `send` says who
  takes it and when. Read that `⏸` line and decide; if your next step waits on the
  answer, run its `waits` line in the same turn. Tell the user in one line what it said —
  never ask them whether to wake anybody: that is the mechanism's call.
- **Whether your letter was read is `sent`'s to say, not its envelope's.** `status:`
  stays `pending` until the letter is archived. One the recipient read and released
  carries `deferred: <time> <note>`: tell the user what the note says, never "not
  taken", and wake or start nobody for it — the wait it names is not a session's.
- **A brief is closed by its outcome, not by being picked up.** An action here that closes
  an item of a brief — a comment, a merge, an answer — sends `reply` in the same turn:
  what was done, where, and whose ball it is now, by when (`--ball 'nobody — closed'` is
  an answer). Partly done is still an outcome.
- **The address is the user's own words.** `send '<their words>' <slug>`; a name the
  directory does not know is refused with its candidates. One candidate fits: resend
  with `--to <identity>` — it delivers and records their words as that agent's name.
  Ask the user only when no candidate or several fit.
- **A relay references the previous letter, never pastes it:** `send … --reply-to
  <identity>/<slug>`, and write only what you add.
- **Send from the project's checkout** — outside it no agent answers to the sender.
- **The user's pending steps come first.** Mail that arrives while the user is in the
  conversation gets one line at the end — except this session's own: a letter on its
  topic, an answer to its letter, a question or a step for the user. Those are taken in
  the same turn, after the user's message is answered. What the user has not answered or
  done yet stays in your answer, a line each.
- **A wait longer than an hour does not live in a session, nor does a reminder at a
  time.** A timer (`CronCreate`, a background `sleep`) dies with `/clear` and with the
  session. A wait goes to a crystal item (`when:` / `(due: …)`); to be woken on the date,
  and for whatever the user asks for at a time ("remind me tonight", "a push to my
  phone at 21:30"), a letter for that time: `send <this project> <slug> --at
  <YYYY-MM-DDTHH:MMZ> --body <file>`. Then the project's intercom session is started and
  does what the body says — **not this one**. It writes no code: work in the code gets no
  promise that it starts by itself, but the line that opens its session, given to the user
  now: `open-line '<topic>'`. When letters hold all that is left, say so,
  offer `/vdm:wrap` and tell the user this session can be closed. A miss that waiting does not undo (a payment) adds
  `--if-missed owner`: not done by `--done-by <time | 4h>`, the owner is woken. Work only
  one machine can do (its disk, its login, a tool that runs there) adds `--on <machine>`,
  not a word in the title; any other letter names none, and any machine takes it.

## In the project's intercom session

Its first turn is `check`, and the inbox is the work. Its start line says so.

1. `check` lists the work: what the session was started or woken for first.
2. Each letter in turn: `take`, read, act, close it — `reply` for a brief, `pickup` for a
   note, `release --note '<what it waits for>'` for one that waits outside the inbox.
3. **Code is not written here** — the working tree is shared with the user's main
   session. Hand the user the step that opens it: `step <letter> --work '<topic>'`, never
   a bare `release --note`, which reaches nobody.
4. **Your notes are yours to commit** where the project grants commit: the crystal and
   memory files this session wrote go in a commit of their own before `close`. No later
   commit takes them; `close` names them and prints the call.
5. **A question for the user is not asked in its pane** — nobody reads it:
   `ask <letter> --question '<q>'`. On exit 3 it names the way to the user's list at HQ.
6. A note the project left itself is not its mail: leave it untaken. One for a time that
   has come (`⏰ due`) is yours: do what its body says, code and questions by 3 and 5.
7. Inbox handled: say what was done, then `close`.

Details, the chain limit, stalled and owner-joined sessions: `references/intercom-session.md`.

## Where the rest is

A `§ <section>` in a script's output or a reference names a heading in one of these:

| File | Its sections |
|------|--------------|
| `references/sending.md` | How an address resolves · The negative scenario · Sending a message · The relay form · A letter nobody waits on is deferred · Examples |
| `references/receiving.md` | Receiving / picking up · Taken on two machines · Closing a brief with its outcome |
| `references/intercom-session.md` | Intercom sessions — the inbox is their work |
| `references/hq-session.md` | HQ sessions — the sheet and what comes from outside |
| `references/sessions.md` | Focused sessions · A focused session's topic · An answer goes to the session that asked |
| `references/questions.md` | A question for the user goes through the session that asked |
| `references/delivery.md` | Delivery is not receipt · A mention gone stale |
| `references/directory.md` | Store location · Identity resolution · Agent directory · Roles · Second remote · Session-start identity check · Configuration Sub-commands · Automatic activation |
| `references/commands.md` | Subcommands — every one with all its flags |

Read the one your situation names before you act on it: sending to an agent that does
not resolve → `sending.md`; an HQ session → `hq-session.md`; a focused session, or a
letter on a topic → `sessions.md`; finishing an entry in the directory → `directory.md`.

## Integration with other skills

| Other skill | Interaction |
|-------------|-------------|
| `/vdm:crystal-grow` | `pickup --grow` promotes a message into a workitem |
| `/vdm:changelog` | The recipient logs the actual work in its own repo's changelog, not the sender's |
| `/vdm:wrap` | the note to a future session of this repository |
