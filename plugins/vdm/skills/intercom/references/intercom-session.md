# intercom — the project's intercom session

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### Intercom sessions — the inbox is their work

A session started with `vdx ai --intercom` carries `VDX_INTERCOM=1` (the name is
vdx's to settle) and is the project's intercom session: the one that takes its
letters. The user's words (2026-10-20): the agent is not interrupted by
messages, and everybody gets messages faster and answers each other. The
user's own session runs `--focused` beside it and stays quiet. Read from the
process, like focused; a session started with both is focused. Before vdm
2.65.0 it was the "mail session", and older letters and transcripts say so.
The user read that as a session for their e-mail (2026-10-28), so the name in
anything the user reads is "intercom session" ("сессия intercom").

**Two kinds, since vdx 0.48.0.** One a letter started (`--detach`) is what the
bullets below describe: nobody sits at it, and it closes itself. One the user
started from a terminal, or joined, stays when its inbox is handled: vdx marks its
tmux session with the option `@vdx_stays`, possibly after it started, and
`vdx ai --close` leaves it open. The user may sit at that one, so for it:

- the live list marks it `(idle, mail, stays)`, and it is woken like an HQ
  session — at once while idle, not while busy or waiting on the user, and
  nobody else in its place; the pointer says the user is there;
- its start line and `check` say the user started or joined it, a question for
  the user is asked there in a plain message, and a question whose session went
  is put there too, not on the list at HQ;
- its letters carry `from-session:` beside `session: mail`: an answer and `ask`
  find it while it lives, and the chain limit still counts the link, since the
  user at the pane is not a move of theirs;
- the questions and the balls of the start line, the arrival line and the line
  about a mention gone stale all work in it;
- `close` says what was handled and that the session stays; `vdx ai --close
  --waiting <n>` still runs and marks the count.

The mark is read at the moment of acting, never kept: the user may join after the
start line said nobody sits there.

- **Woken at once.** When the recipient has a live intercom session on this
  machine, `send`, `sent` and the receipt after `pickup` wake that one, ahead
  of the session where the user typed last and without the 15-minute window:
  nobody sits at it. Its pointer says what to do — *"You are the intercom session:
  take it and handle it — /vdm:intercom take <slug>"* — with no "not urgent". The
  live list marks it `(idle, mail)`. On the user's other machine it is named
  from its transcript, like any session: *"its intercom session was active 2 min
  ago"*. Two kinds of letter are not its own: one on the topic of a live focused
  session, and the answer to a letter of a session still there (§ An answer goes
  to the session that asked).
- **Not when it is stalled.** An intercom session that has stood `waiting` for 30
  minutes or more — a prompt or a limit screen, and nobody sits there to answer —
  is woken by nobody: `send` and `sent` say `→ do not wake here`, name it as
  stalled and for how long, and the letter waits. Tell the user once: closing that
  session lets the next send start a fresh one. The threshold is vdx's own, below
  which a waiting intercom session still counts toward its machine limit. Field
  case (this repository, 2026-11-14…19): one stood five days on the weekly-limit
  screen and took every wake of the project while 27 letters piled up (vdm 2.85.0).
- **The inbox is the work.** Its session-start line says so instead of the
  pending count: check now and at every wake, then each letter in turn — take,
  read, act, close with `reply` or `pickup`, or `release --note` one that waits
  for something outside the inbox.
- **Its `check` is a work list.** First the letters waited on (`waits:`) — what
  the session was started or woken for — then the open ones, each oldest first and
  in full; the rest of the inbox is one count line by kind: released with a note,
  waiting on the user's step, answers to a session still there, on a focused
  session's topic, notes the project left itself (not a letter a program of it wrote,
  `session: program`: that is open work), taken elsewhere. `check --all`
  lists every letter. The owner (2026-12-01): «зачем мы раз за разом трогаем
  сообщения которые ждут чего-то» — 119 intercom sessions since 11-28 had been
  listed 1442 letters and took up about 269. The selection is one function, read
  by `close`, by this list and by `open-set`, which code that wakes an intercom
  session asks (the access layer's alarm), so the three cannot part. HQ, focused
  and ordinary sessions keep the full list: the user asked there, and an HQ
  session's own letters are told apart by other rules (§ HQ sessions).
- **No wait longer than an hour.** An intercom session holds a short wait itself —
  CI for ten minutes. A longer one goes out of it: into an item of the crystal
  (`when:` with its `check:`, or `(due: …)`), and the session ends with `close`. A
  timer inside the session (Claude Code: `CronCreate`) lives in its memory only: the
  session closes, tmux falls, the machine restarts — and the timer is gone, while the
  session holds a slot of vdx's machine limit for days. Field case (2026-11-30): an
  intercom session set a timer two days ahead and told the owner "do not close this
  session". The date goes to a letter for that time, a note to the project itself:
  `send <this project> <slug> --at <YYYY-MM-DDTHH:MMZ> --body <file>`, the body naming
  the crystal and its item. Until then the letter is nobody's — `check` counts it,
  `open-set` and `close` pass it over; from then it is waited on, though nothing
  rewrites it: `wake-at:` is compared with the clock. The access layer's clock (the
  owner's choice of 2026-11-30, form agreed with it 2026-12-01) starts the project's
  intercom session on the machine where it fires, and that session's `check` lists the
  letter first. The item in the crystal stays the truth; the letter only wakes.
- **The machine, when only one can do the work.** `--on <machine>` writes `wake-on:` and
  `standby-at:` (an hour after its time, or half the way to `--done-by` when that is
  sooner). At its time the letter is work on that machine alone: another counts it as
  "for another machine", `open-set` there does not give it to the clock, and `take`
  refuses it. From `standby-at:` on, untaken, it is work on any: the machine named may be
  asleep, and a letter nobody does is the worse end. There `check` and `take` say ⚠ that
  the machine is not the one. Do what does not need it; pass the rest on with the
  `send … --at … --on …` they print, for a time that machine will be awake, then `pickup`.
  Without `--on` any machine takes the letter, and that is the rule: name one only where
  the work would fail elsewhere.
- **What a miss of its deed costs, the letter says** — its author decides.
  `--if-missed owner` when a miss harms and waiting does not undo it: a payment, a
  date someone else holds. `--done-by` when the deed needs longer than the
  access layer's default: a time, or a span after `--at` (`4h`), which spares a UTC
  time written by hand. By then the letter is closed — `pickup` or `reply` — or
  released with a note; not, and the deed counts as not done: the access layer says so
  at HQ, and wakes the owner when the letter asks. The intercom session that takes it
  sees both beside it in `check` (`⌛`): one that cannot do the deed releases it with
  its note before then. One it took and died holding stays taken by a session that is
  gone — not open again, since a second session would pay twice — and waits for the
  owner; `open-set --json` lists it under `dated` for the clock.
- **What stays out of it.** Work that changes the code is left for the user's
  main session as a crystal (`/vdm:crystal-grow`, or `/vdm:crystal-bud` on an
  active one): the two sessions share one working tree, and an edit here rides
  into the other's commit. Only the user opens that session, so in the same turn
  they are told: `step <letter> --work '<topic>'` (§ A question for the user goes
  through the session that asked), never a bare `release --note`, which reaches
  nobody. **Nor an outcome alone:** a ball "<this project> main session — …" goes to the
  brief's sender, and that session never hears of it. `reply`, and `send --reply-to` to
  the sender, exit 5 on such a ball and send nothing until the user has been told: by
  `step` on the letter, by a letter to their list at HQ that names it, or, when the
  outcome goes to that HQ, by the line that opens the session in the outcome itself.
  Run the line the refusal prints, then the same command again. Not asked of: an item
  that names a queue the project raises itself, and a letter named by an open crystal
  item with a date, `(due: …)`. A crystal item without a date frees nothing. In a
  session the user sits at nothing is refused. Field case (2026-12-20): six reports
  left so, in a crystal too, were found when the user asked a day later why nobody had
  come to them. A question for the user is not asked in its pane,
  which nobody reads. On a letter it goes to the session that wrote the letter
  (§ A question for the user goes through the session that asked); with no such
  session, or on no letter, one line goes to the user's list at HQ (the access
  layer's `hq <project root> --obligations` names it). Either way the session
  takes the next letter without waiting for the answer.
- **A chain between intercom sessions stops.** A letter written in an intercom session
  carries `session: mail` in its envelope. When an intercom session continues a
  chain (`send --reply-to`, `reply`) whose last 3 links all carry it, the
  link is refused with exit 4 and nothing is written; the question goes to
  the user at HQ instead, and `reply` leaves the brief in the inbox. A link
  from any other session — one the user works in — ends the run; a program's letter
  (`session: program`) neither counts nor ends it. The user
  accepted the rule as a condition of the mode, since agents answering each
  other fast may agree on what is the user's to decide; the count of 3 is ours.
- **Started by the sender, in any project.** A letter that arrives by sync
  starts nothing by itself, so the sender starts the recipient's intercom
  session on its own machine. That happens when four things hold: the letter
  is waited on (§ A letter nobody waits on is deferred), the recipient has a
  working checkout here, no intercom session of it is live here, and the vdx
  here is 0.63 or later. A checkout is a working clone: the
  harness's own copy of a plugin's repository (`…/plugins/marketplaces/<name>`,
  `…/plugins/cache/…`) is passed over — nobody works there, and the harness does
  not trust it. `role --path` passes it over the same way. Then `send` (and
  `reply`) prints `📮 … start it with your shell tool` and the command,
  `vdx ai --intercom --detach '<checkout>'`. Run it in the same turn — after the
  body is written, as with a wake. vdx keeps one intercom session per project
  and machine, so a second start does nothing. Its first turn is
  `/vdm:intercom check`, so no wake follows the start and no other session is
  woken: two sessions would only do the letter twice. `sent` names the same
  start for a letter still lying there.
  **At work on the other machine: no second one here.** When the recipient's intercom
  session wrote its transcript on another machine within 15 minutes and has not closed
  itself, `send`, `sent`, `waits` and `topic` name it and print one line instead of the
  start: `vdx ai@<host> … --intercom --detach; case $? in 0|3|5) ;; *) <the start here>`.
  Run it whole. The session there stays the only one; closed meanwhile, it is started
  there again; that machine asleep or out of reach, one is started here, so a waited-on
  letter is not left to a transcript. Fifteen minutes: of 242 intercom sessions of two
  weeks, 13 were ever silent for longer. Two sessions of one project started seconds
  apart still happen — the transcript travels too (§ Taken on two machines).
  **On the other machine.** A waited-on letter whose recipient has no checkout here
  gets the line that starts its intercom session where it works — `vdx ai@<host>
  '<path>' --intercom --detach` — from its latest transcript there: the session-start
  line names vdx's host beside the machine (`on `<machine>` (vdx `<host>`)`), since
  `vdx ai@` takes vdx's name, not the system's, and the path is that session's
  `cwd`. `send` names it as the move if nobody takes the letter within 15 minutes;
  `sent` names it once the letter is that old. Exit 4 (it did not start) or 5 (that
  machine is full): only then the user gets the line. The owner's choice of
  2026-11-30: the sender raises the recipient itself.
  **No key, and the brake is vdx's.** Every intercom session is a whole agent
  session; until vdm 2.83.0 a project switched it on with `intercom.session:
  true`, and only there was it started (the user's word, 2026-10-22). The owner
  took the key away on 2026-11-17: a letter is routed by its kind, and the brake
  on cost is vdx's limit of intercom sessions per machine (0.63.0: one per 5 GB
  of memory, at least two; one waiting over 30 minutes and one the user started
  are not counted). A start past the limit exits 5: no error — vdx prints
  `⏸ queued: …` with the place, starts it when another closes, and the letter
  waits in the inbox meanwhile; nothing more to do. A vdx older than 0.63 holds
  no limit, so it starts nothing, and a line says so; with no vdx at all,
  nothing is said and the letter goes as without it. A `session` or
  `mail-session` left in a project's settings decides nothing. Crystal
  `intercom-session-no-key`. When the start
  fails, the command exits 4: the agent did not come up, whatever stopped it,
  and vdx prints the text of its pane; the letter waits in the inbox meanwhile.
  One such case has a move of its own: a checkout Claude Code does not trust yet
  on this machine (a new folder, or one that moved). From vdx 0.39 nothing starts
  there, and the output names the command to run at a terminal. Hand that command
  to the user, who runs it once and answers the trust prompt. An older vdx answers
  `✓ running`, and the session waits at that prompt with nobody at it. `send` says
  so beside the start.
- **A note to its own project is not its mail, unless its time has come.** One with
  `wake-at:` in the past is what this session was started for: do what the body says. The
  part that is code goes to the user by `step`, a question by `ask`: a note has no session
  behind it, so both exit 3 and print the line that puts it on the user's list at HQ and
  then releases the note as theirs. An ordinary letter from the project to
  itself, a note for its next session (`/vdm:wrap`), neither starts nor wakes
  the intercom session. Its start line tells it to leave such a letter untaken: if
  the intercom session archived the note, it would never reach the session it was
  written for.
- **It ends itself with `close`.** Once the inbox is handled, the intercom session
  says what was done and runs `/vdm:intercom close`. That is refused outside an
  intercom session, and while a letter nobody took is in the inbox (one may have
  come in after the last check); one released with a note is handled; and while the store
  cannot be reached (exit 6): what waits there is not known (`directory.md` § When the
  store cannot be reached). Otherwise it runs `vdx ai --close --waiting
  <n>`, n being the letters in the inbox it took and left for the user, those
  waiting on a step of theirs (`step`) — and
  those a session of this machine took and is gone, which wait for the user
  too — read from `taken:` and kept nowhere. vdx marks the project's other tmux sessions on
  this machine with that n and closes the intercom session's pane; the turn ends on
  its result.
  A session that took no letter waits up to 90 s in `close`, where the store is synced: the
  letter it was started for may still be on its way from the machine that wrote it. One that
  comes is named like any letter nobody took.
- **Its notes go in before it ends, where the project grants commit.** A crystal or
  memory file this session wrote — by its transcript: an Edit or Write on it, or a
  Bash call that names it and writes — and that has no commit keeps `close` refused,
  like a letter nobody took. The next commit in this tree names its own paths and
  takes none of them, so a session that ends on «the main session will commit» leaves
  them to nobody (the machines agent, 2026-12-17: 142 lines in two crystals, up to 20
  days, nine of the ten sessions intercom ones). `close` names the files and the call:
  `git add -- <paths> && git-guard-prepare '<subject>' -- <paths>` — the helper
  commits these paths alone. Run it as printed: where the helper is not on PATH the
  call names it by its path. A file another session changed is not named. A check or
  a hook refuses the commit and the cause cannot be fixed here: `close --leave-notes
  '<why>'` closes and names them. vdm-git is installed and its helper is nowhere: the
  session closes, and one line names the notes that stay. Where commit is not granted, `close` says nothing of
  notes: the session start names notes a day old to whoever opens the project next.
