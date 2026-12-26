# intercom — taking letters and closing a brief with its outcome

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### Receiving / picking up

When the session-start line (or the opt-in reminder, or the user) reports
pending messages:

1. `intercom.sh check` → list what's waiting.
2. Read the message file(s). A letter `check` shows as **taken by** another
   session is that session's — leave it. Unless `check` says *that session is
   gone*: the mark names a session of this machine, and the session with the id
   it carries is not live here — its pid answers nothing, or its socket is gone.
   Nobody removes the mark when a session ends, so the letter waits for no one:
   take it over with `intercom.sh take <slug> --force`. The session is told
   apart by its id, not its name: the harness derives the name, two live
   sessions of one project may share it, and `--resume` gives the same session
   a new one. A mark from the user's other machine is not checked from here,
   and `check` says so; it stays that session's unless the user says that
   session is over. A mark written before marks carried an id, whose name no
   live session here has, is *not checked* either — a session resumed since
   goes by another name: look at its transcript, and `--force` only once it
   shows that session ended.
3. Before you start on a letter, take it: `intercom.sh take <slug>` — the first
   step, before you read it in depth or touch anything; `check` prints the
   command beside every letter nobody has taken. The mark
   (`taken: <machine>/<session name> session:<id> <time>`) travels to the user's other machine:
   seconds as a rule, 82 s and over a quarter of an hour in field cases. `take`
   refuses a letter whose mark has arrived — leave the letter and tell the user — and one
   whose newer version is announced and still on its way: `not yet`, run it again. A mark
   not announced yet it cannot see; what happens then is § Taken on two machines.
   `--force` takes over from a
   session that is gone; `check`, `sent` and the refusal of `take` name it when
   that session is of this machine. A note you only archive needs no `take`:
   `pickup` writes the mark on its way to the archive.
   A letter you took that waits for something outside the inbox — another
   agent's move, a deploy, the user's word — goes back with its reason:
   `intercom.sh release <slug> --note '<what it waits for>'`. The mark goes,
   `deferred: <time> <note>` takes its place, `check` shows the note and the
   `take` that picks it up again, and `close` counts it as handled. The
   sender's `sent` shows the note too, and wakes nobody for the letter — so a
   letter filed into a crystal is released with a note that names the crystal
   (`--note 'filed into crystal docs/tasks/<slug>; outcome after the commit'`). The note
   names what the letter waits for — an answer, a deploy, a date — not a
   session: a session ends, and a note waiting for it then says nothing (hq,
   2026-10-29: three letters released "for session X", X closed). Without
   `--note` the letter is simply given back. Field case (a demo project's agent, 2026-10-24): a
   letter asked for a change only after another agent's move, which had not
   happened; with no way back the mark of a closed session would have stayed on
   it and refused the next one, and it was removed by hand with `sed`.
   A letter you took can become another session's: the session it answers comes back,
   or a focused session comes to its topic. `check` then says `no longer yours`, `reply`
   and `pickup` refuse it, `close` waits. Give it back with a bare `release <slug>`: that
   passes with no `--force`, and until then your mark keeps the letter from that session.
   Work you already did on it, name to the user (field cases 2026-11-06, 11-09).
   A note to yourself is read against the clock: `pickup` prints the local time
   beside it. A move the note binds to a later time («с утра», «завтра») is named
   deferred, not proposed — the note may have been written for the morning and
   picked up the same evening (field case, 2026-10-21). Two things are not a
   later time. A due date (`due:`, «по сроку», ⏰) is a deadline, not a start:
   the item can be done now. A move bound to an event («после сбора») is due once
   the event happened — check whether it has before calling it deferred. Field
   case (echelon, 2026-10-24): every dated item of a note was read as deferred
   and the owner was told «сегодня ничего»; one waited on an event two hours
   past, the others carried `due:`.
4. Then either:
   - **Act now** → do the work, then `intercom.sh reply <slug> --done … --ball …`:
     the outcome goes to the sender and the letter is archived in the same step.
     A letter that asks for nothing — a note, an answer to yours — is archived
     with `intercom.sh pickup <slug>` (status flips to `done`).
   - **Promote** → `intercom.sh pickup <slug> --grow`, then run
     `/vdm:crystal-grow <slug>`, seed the workitem from the message body, add the
     Next action it prints (the outcome owed to the sender), and archive with
     `intercom.sh pickup <slug>` once grown. Use this for a brief that defines
     real ongoing work.

     Seeding is retelling, not pasting: the workitem belongs to your repository,
     and the brief is another agent's text, addressed to you rather than to
     whoever reads your repository. Its address goes into `Basis-detail`. In a
     published repository, the retelling names people and other agents by role
     (crystal-grow → the provenance rule), and so does the printed
     `Outcome to <sender>` line. `reply` reads the recipient from the letter's
     envelope, so the name in that checkbox is only a label.

**A letter and what continues it are one piece of work.** `take`, `pickup` and `reply`
print a `⛓` line when the letter has a neighbour in its chain: a correction whose brief
lies here untaken — take both before you start; a continuation nobody has taken — read
it before you act on this one; one another session took, or a letter this project
already wrote on it — settle with that session who does the work. Field case
(2026-11-17): one session took a correction, another its brief two minutes later, and
two drafts of one letter came out, the cancelled one on the user's sheet.

**Taken on two machines.** Two sessions can both pass `take` before their marks meet.
Both machines then hold the same files, and both read whose the letter is from them: an
archived copy means it is closed; otherwise the earlier `taken:` mark keeps it (the same
second: the smaller mark text). Whose it is, is read from the files alone.

- **The other session is told in its running turn**: `✋ Stop work on a letter this
  session took`, after the first call that follows the other mark's arrival, or at the end
  of the turn. Do nothing more for that letter — no edit, commit, letter, reply. What you
  already did for it outside the conversation, name to the user or in your outcome.
  `take`, `reply` and `pickup` refuse it as another session's from then on.
- **`take: not yet`, and `⏳ not work yet` in `check`**: Syncthing has announced a newer
  version of this very letter and not brought it. It was taken or closed on the other
  machine, or its sender added to it: work done now is done twice, or by the old text. Do
  the other letters, wait a minute, run `take` again: it answers by what arrived. It
  refuses for 15 minutes from the time that version was made; then it passes with a
  warning, so a letter somebody waits on does not hang on a sync that has stopped.
- **`⚠ … this inbox may be old`**: Syncthing here does not answer, or no other machine is
  connected. The letters are work as usual; what cannot be undone waits for the sync or
  for the user's word, and your outcome says the inbox was not in sync. One machine of
  several being away is not said, and a letter taken on that one looks open here.
- **What stays open:** the work done between your `take` and the arrival of a mark that was
  not announced when you took: the other machine announces a change some 15 s after it is
  made, and one that is away announces nothing. No pause in `take` would cover it, so
  before a step that cannot be undone on a letter another machine may also have (a
  payment, a letter to a person), look at `check` once more.
- **The session that keeps it** does nothing special: its next `release`, `reply` or
  `pickup` puts the files together again.
- **`check`** says `⚔ one letter, two marks` for such a pair, and names both. Syncthing's
  copy with another body is a second letter that got the same name, and is said to be one.
- **`🧹 closed already`**: the letter lies in `_done/` with the same `created:`, sender and
  body, and sync brought this file back. No work in it: `pickup <slug>` removes it, no
  `--force`. It raises nobody and is counted nowhere.
- **`🔁 came back with new text`**: the same letter was closed, and this file holds more
  than the archived one — its sender adds to a letter until it is taken, and had not seen
  the take. Run the `diff` the line prints: what is only in this file is the work, and it
  is written nowhere else; the rest is done, do not do it again. Then `reply` or `pickup`
  as usual: both texts stay in the archive.

Field cases: 2026-11-03, 11-09, 11-16 and 12-17 — the work done twice in two of them
(crystal `intercom-take-race`).

**The user's pending steps come first.** Three exceptions, all of them this
session's own: a question or a step for the user on a letter of this session is
put to them in the same turn (§ A question for the user goes through the session
that asked); a letter on this session's topic or an answer to its letter is its
work, taken in the same turn after the user's message is answered (§ A focused
session's topic, § An answer goes to the session that asked). Other mail that arrives
mid-session — a wake, the opt-in reminder, a receipt — is almost never urgent, and the user may
be in the middle of steps you handed them: a commit to run, a push, a decision
to make. Then, in that turn:

- do only what needs no user: read the letter, `pickup`, a one-line receipt or
  reply;
- leave the full review — memory, docs, answers, new work — until the user has
  closed their steps or tells you to switch;
- **mail that comes in while the user is in the conversation gets one line**, at
  the end: "letter X is waiting". That holds for the arrival line on the user's
  message (§ Delivery is not receipt) and for a wake that started a turn anyway.
  The mail itself is not retold;
- **what the user has not answered or done yet stays in your answer, a line each**,
  until they have: the question in a few words, the step with its command. Not the
  whole table again: that only pushes the user's own text away. What is still on
  their screen you cannot see, so it is no reason to leave one out: every turn the
  mail starts moves the questions further up.

Field case (product, 2026-09-25): the user had been handed a commit, a push,
an MR and a Jira comment; a mail reminder arrived, the session switched to the
mail, and the steps ended up far up the screen. The owner: *"if something
important is expected from the user — don't grab it; or do, but briefly, and
only what needs no human."* That is why every wake pointer and the opt-in
reminder end with "not urgent: the user's pending steps come first".

The second field case runs the other way (echelon, 2026-10-01): the user was
answering a round of questions, a wake made a turn, and the turn ended with a
table of the open questions — the very ones the user was answering, already on
the screen. The user: *"you are busy with me, you can't answer automatically
anyway — you just keep me from focusing."* Hence a line each, and no table.

### Closing a brief with its outcome

A brief is closed by its **outcome** reaching the sender, not by being picked
up. Field case (product, 2026-09-29): a brief said "return nothing if you close
it in the tickets"; the item was closed by a comment in the ticket, posted
through the external-access tool, and the sender was told nothing. The sender's
track kept the obligation on the owner, who had done their part. A collector
that gathers ticket comments would have brought it in hours later, and not tied
to the obligation it closed.

So:

- **An action here that closes an item of a brief** — a comment, a merge, a
  deploy, an answer to a person — sends the outcome back **in the same turn**,
  even when the brief asked for nothing back. A collector is the fallback, not
  the channel.
- **Partly done is still an outcome**: what is done, what remains, and whose
  ball the rest is.
- The outcome states three things: **what was done, where** (the link), and
  **whose ball it is now, by when**. The last one is the one that gets forgotten,
  and it is the one the sender's track needs.
- **A thread you run for someone else owes its outcome twice.** A brief that hands
  you a correspondence with people — you write, and the answers come to the user's
  mail, not to the sender — is answered as it goes and at its close. As it goes:
  an answer that changes the sender's plan goes back in the turn it arrives (a
  second outcome takes a slug of its own, below). At the close, which you set by a
  criterion: every question of theirs answered, yes or no, or the channel leads no
  further. A dead end is a close too, and it is said: the sender stops waiting. A
  "still waiting" with nothing new is not sent — the sender's own open item says
  that already. What goes back is the conclusion, not a copy of the letters. The
  owner (2026-09-10): the answer goes back to the agent that came with the request,
  both along the way and once the topic is closed.

```bash
intercom.sh reply <slug> --done '<what was done>' --link <url> \
  --ball '<who holds the ball — what ⏰ YYYY-MM-DD>'
intercom.sh reply <slug> --body <file>          # an outcome you wrote out in full
```

The recipient and the `reply-to` link come from the letter's own envelope, so
there is nothing to look up. The letter may still be in the inbox (then it is
archived in the same step) or already in `_done/` (the crystal path). `--done`
and `--ball` repeat, one per item. Each `--ball` is rendered as an open item,
`- [ ] <who — what ⏰ date>`, the shape of a pending line, so the sender can
move it into its track as it stands. When nothing is left: `--ball 'nobody —
closed'`. A second outcome of the same brief gets a slug of its own.

The outcome is named `<slug>-outcome`, and `<slug>-outcome-<your identity>` when
the same brief also lies in another agent's inbox or archive — one brief sent to
several agents. Whether a name is free is checked on this machine only; two
agents answering one brief from two machines got one name, and Syncthing kept
the second answer as `<slug>-outcome.sync-conflict-…` (2026-10-09). `check`
lists such a copy, whose body is another, as the second letter it is and offers its `pickup` by the
copy's own file name.

**One answer closing several briefs** names each of them in its text. `reply-to`
holds one link, and intercom counts a brief as answered when **a letter from you
to its sender names its slug** or its path — measured on the store 2026-09-29, a third of the
briefs that no `reply-to` pointed at had been answered in exactly that way.

Where intercom sees a brief taken without its outcome, it says so:

- **`pickup`** of a letter from someone else that is not itself an answer, and
  that no letter of yours back to its sender names, prints the `reply` that closes
  it.
- **`pickup --grow`** prints the outcome as a Next action for the new crystal:
  the work starts after the letter is archived, and a named checkbox is held by
  the crystal's completion gate, not by memory.
- **`reply`** whose ball you hold yourself — an item `<you> — <what>`, under any
  name the directory knows you by — prints that item to write into your
  crystal's Next actions, unless an open item of a crystal here already holds
  it: has its text, or names the letter you answer by its slug or path. An item that only says
  "outcome to the sender" is ticked by the last reply: a ball that outlives it needs an
  item of its own. The letter goes to the sender's store and nothing in your repository
  reminds you. Field case (2026-10-23): a promise made in a reply was found
  undone two weeks later, when the fault it was about came back.
- **A ball a letter leaves with you** — an item `<you> — <what>` in a letter
  you pick up — is named the same way: `pickup` prints it, and the start line
  of each later session lists it ("Balls you hold…") while your home does not
  hold it. The home is every crystal here, whatever its status, and the files
  `comms.pending-paths` declares. `<you> — nothing` (`ничего`, `ничего от вас`,
  `ничего; пункт закрыт`) is no ball; with a condition or a job after it, it is one.
  A ball counts as held when the home has the
  item's text (the date after ⏰ does not matter), when it names the letter by
  its slug or its path, `…/_done/<slug>.md` — a crystal grown from it or citing
  it — or when your answer went back: a brief's outcome, or an answer to an
  outcome. That answer is a letter of yours to its sender, later than it, that
  names it; a question or a step for the user is none, and one that leaves a ball
  with you closes it only once your home holds that ball. Only letters picked up
  in the last 14 days are read. A
  ball that lives somewhere this does not read (an HQ's track, another
  project's file): `ball-home <letter> '<where>'` says so in the letter's own
  envelope, and it is named no more. Field case (HQ, 2026-10-27): of 19
  picked-up letters with the ball on the HQ, two had no item at home; an answer
  another agent needed for its next step reached it only when the owner asked.
- **A letter that replaces earlier ones** — "the earlier letters can be
  archived", a new version of a plan — withdraws their text, not by itself the
  work they left with you. Before archiving it, read what of the earlier letters
  was on you, and write into your home, for each, its move or "withdrawn,
  because …". A capability the letter describes for you to switch on at your
  side is a ball even with no Ball list: the check above sees only items
  `<you> — <what>`, so this one is yours to see. Archive in a batch only letters
  that leave no move. The sender's side: `/vdm-comms:letters` § 14. Field case
  (HQ, 2026-10-21): a letter that replaced earlier ones went to the archive in a
  batch of ten; the hook agreed three days before as the HQ's was written by
  nobody, and three weeks later nine edits of a draft passed unchecked.

`reply` answers **your own inbox** only. Continuing someone else's letter is a
relay: `send <to> <slug> --reply-to <ref>` (§ The relay form). A letter whose
envelope names a sender no agent answers to is refused with its own message,
nothing archived: find out who wrote it, then answer with `send <identity> …
--reply-to <you>/<slug>`.
