# intercom — HQ sessions

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### HQ sessions — the sheet and what comes from outside

The user (2026-11-03): the sheet, tracking and what comes from outside go into a
session of their own, and the project's ordinary session is then a working one, so
those signals neither fill its context nor pull the thread away. A session started
with `vdx ai --hq` carries `VDX_HQ=1` (the name is vdx's), read from the process
like the two others. That makes four kinds:

| Session | Its work | Who sits at it |
|---------|----------|----------------|
| ordinary | the work at hand | the user |
| focused | one topic | the user |
| HQ | the sheet, what comes from outside, and the letters that reach it | the user |
| intercom | what other agents want | nobody |

HQ and intercom are two sessions, and the line between them is a route, not a ban:
the user's word sends either one to the other's work.

- **In an HQ session letters are the work, not a reminder.** The user (2026-11-03):
  it should be more active, and their word is for when an answer needs it. A hook line
  that said "one line that it waits" made a session hand them `/vdm:intercom check`
  in place of the two questions its letters held. So: answer the user's message, then
  in the same turn take each letter and handle it. Ask the user only where the answer
  needs their decision: in this session, in words, with your recommendation, never a
  command for them to run. `/vdm:intercom check` in an answer to them means the work
  was not done. This is the opposite of an intercom session, whose pane nobody reads:
  here the question goes into the pane, and when `ask` has no session to ask through
  it says so instead of naming the list at HQ. The start line (👑) counts what waits
  for this session and says "check now"; with nothing waiting it says nothing, and
  the access layer names the role.

- **Ready to break off at any moment.** The start line 🧷 says it, whether letters wait or
  not: what the session leaves open goes into its file in the turn it appears.
  `/vdm:wrap` stays the user's check, not the moment things get written.

- **The intercom session's letters are not the HQ session's.** A letter from another
  agent with no question for the owner goes to the project's intercom session — live
  here, or started by the sender (§ Intercom sessions) — and the HQ session's arrival
  line does not name it, nor does 👑 count it: naming it would start a race of two
  sessions for its `take`. The same rule `send` routes by decides, so the same vdx
  does: with no vdx able to start one and no intercom session live, such a letter is
  the HQ session's, as before. Its own stay: questions for the owner (`ask: owner`),
  answers to its own letters, letters an intercom session wrote to this project. The
  owner's model (2026-11-17): HQ is for the sheet, what comes from outside and the
  owner's questions; intercom — what other agents want (vdm 2.84.0).

- **While an HQ session of the project lives on this machine, an ordinary session
  is quiet on its hooks.** No `[comms]` lines, no inbox count, no 📤, ↪, 📂 or
  📥, no ⏳ or ⏰ of crystals, no line about lessons to lift; the arrival line names
  only answers to its own letters. Its start line says who it is and why (🔕). The
  rules, the guards and the list of active crystals stay, each with its first step
  (`▶`, `▷`): where to start is a part of the crystal. An intercom session keeps
  what it had.
- **A focused session loses `[comms]`, ⏳ and ⏰ too, while the HQ session lives.**
  The rest of its rules were already those of § Focused sessions, and its own start
  line and topic stay. With no HQ session it gets them back: a user working in focused
  alone has no other reader for them. So it is not told at start of a date past due
  even in the crystal it works on; `/vdm:crystal-cave` shows that.
- **Asked at every hook, with nothing stored:** an HQ session may start or close in
  the middle of a working one. A letter not named while it lived is named on the
  first message after it closes.
- **Wakes.** An intercom session comes first, and starting one where none is
  live, as ever. Otherwise the live HQ session is the one woken: at once when it is
  idle, with no 15-minute window, and not while it is busy or waiting on the user,
  when the letter reaches it as a line with their next message there. The price is
  named: a letter may start a turn while the user reads its last answer. Its pointer
  says "take it and handle it now". The ordinary sessions are not woken at all,
  wherever the user typed last. A letter on a focused session's topic and an answer to
  a letter of a session still there go as before. The live list marks it `(idle, hq)`.
- **A note to its own project is not its work.** A letter from this project to itself
  with no `session:` mark and no session named in it was written with the user at the session, for the next such
  session (`/vdm:wrap`). It wakes nobody while an HQ session lives, the HQ session's
  start line does not count it, its arrival line does not name it, and `check` says to
  leave it and offers no `pickup`: archived there, it never reaches the session it was
  written for. A letter an intercom session wrote to its own project carries
  `session: mail`, nobody sat there to ask, so it wakes the HQ session and is its to
  take; so is any letter carrying `ask`.
- **A letter a program of the project wrote is work.** A cron or launchd pass sends it with
  `--from-program` and the envelope says `session: program`: an alarm, not a note, though it
  comes from the project itself. The HQ session counts, names and takes it, unless an intercom
  session is live here: that one takes it then. Nobody is behind it to answer: `pickup` once it is
  handled, `step` or `ask` for the user's part (exit 3 and the line for the list at HQ).
- **A note an HQ session leaves its project is for the next HQ session.** `send` from an
  HQ session to its own project writes `session: hq`, and an HQ session counts, names
  and takes such a note as its own; `check` says so. In an HQ project the next session
  is an HQ session, and unmarked such notes read as notes for a working session nobody
  opens: measured 2026-12-01, notes `/vdm:wrap` left in HQ sessions lay up to 26 days
  in the inboxes of HQ projects. A note written before the mark keeps the old reading.
- **What it wrote to a focused session of its project comes back to it.** The brief
  (`send <this project> … --topic`) names the HQ session as its author, not
  `session: hq`, and the outcome, a question or a step on it is this session's: woken
  for, named on arrival, counted, `check` says "yours". The HQ session gone, the next
  one has them. A brief whose focused session has not opened yet is left alone while its
  author is there, and `check` says so; author and focused session both gone, it is the
  next HQ session's (`sessions.md` § An answer goes to the session that asked).
- **It gets everything else an ordinary session got.**
- **This machine and this project only.** A session on the user's other machine does
  not quiet this one, and a worktree beside the checkout is not yet the same project.
