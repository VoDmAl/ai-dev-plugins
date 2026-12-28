# intercom — waking a session: live sessions, the arrival line, sent, a mention gone stale

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### Delivery is not receipt

A letter in an inbox is read only when somebody runs `check`. Field case
(hq → product, 2026-09-14): a reply lay unread while the recipient's
session was alive and working next to it; a brief beside it lay three days; the
sender counted both as delivered. Measured on the whole store 2026-09-24: about
110 letters unpicked, 20 from one sender, the oldest 19 days — and nobody saw
it, because `check` shows only what came in.

So three things happen on top of the inbox, and none of them replaces it:

- **For a letter that is waited on** (a deferred one wakes nobody, § A letter
  nobody waits on is deferred), **`send` names the recipient's live sessions on this machine** — sessions of
  the harness whose working directory lies inside one of the recipient's
  registered checkouts, with a live process and socket — and **which one to
  wake**. When it prints `→ wake one: <session>`, wake that one session in the
  same turn with your cross-session message tool (Claude Code: `SendMessage`),
  using the text it printed. That text is a **pointer**: its first line names
  the slug and the sender, and it ends with how to read the letter. Never paste
  the brief into it — the inbox stays the truth. After a scaffolding `send`,
  wake only once the body is written; with `--body` the letter is complete and
  you wake at once. When it prints `→ do not wake here`, wake nobody: the
  letter waits, and the line says for what. When it prints `📮 … start it`,
  run the command it names instead, and wake nobody (§ Intercom sessions). The
  command stands on the `📮` line, and again as the second line of the output and
  the one above the last, so a filter on the output keeps it; the last line of
  `send`, `reply`, `ask`, `step` and `answer` is always `staged message → <path>`.
  When the address reads `<session> [ref] (… live sessions here go by …)`, two
  live sessions share that name: take the ref from the row your agent listing
  (Claude Code: `ListAgents`) shows with the tmux pane the line names, and
  address `<session> [<ref>]` — the bare name does not say which.
- **Not a session the user may be at.** A message into an idle session starts a
  turn at once, and into a busy one it lands in the middle of the work — either
  way on the screen the user is reading or typing into. So the session is woken
  only after standing **idle for 15 minutes** or longer — `idle`, or `shell`
  (the turn is over, a background task of the session still runs); `busy` (a
  turn is running), `waiting` (a question or a permission on its screen) and any
  other status make the letter wait. Measured 2026-10-13 on 4327 of the user's turns:
  half came within 3.3 minutes of the turn before them, 78% within 15. A letter
  that waits reaches that session as **one line with the user's next message**
  there (below) — no turn of its own. A session file without a status, or idle
  with no time stamp, gives no verdict and is woken as before. Three exceptions,
  all for the one session a letter is for — the one whose letter it answers, or
  the focused one on its topic: an answer to a letter with `waits:` (that session
  ended its turn on the wait), a session an agent started that the user has
  not joined (`@vdx_by` on its pane, no `@vdx_stays`), and one the user has left —
  they typed, after its turn ended, in the session that sends the letter or in
  another session of its project. Idle or `shell`, each is
  woken at once, and the wake line says why. Busy, the second kind hears of the
  letter in its running turn (`references/sessions.md` § Heard mid-turn), and the
  line says that instead of "your next message there", which nobody would write.
- **A letter the window held, at the user's next message to you.** `send`, `sent` and
  `topic` note a letter they print `→ do not wake here` for. When the user writes in
  your session next, they are not in that one: a line `⏰ A letter sent from here waits`
  names it once, unless it was taken, closed or heard of there meanwhile. In that same
  turn run `sent` and wake the session its line names; nothing in it is the user's to do.
- **One session, where the user typed last.** A project may have sessions on
  two of the user's machines, and a cross-session message reaches only this
  one. The harness marks every turn the user typed (`"turnOrigin":"human"` in
  the session's transcript under `projects/`, which travels between the
  machines). `send` wakes the live session here that holds the user's last turn
  in the recipient's project; if that turn is in a session not on this machine,
  nobody is woken here; with no turn of the user's in the last 12 hours, it
  wakes one session here, the most recently active of those nobody may be at.
  The session where the user typed last is not swapped for another when the
  user may be at it: the letter waits for it. An intercom session's launch is
  not a turn of the user's, though the harness marks it so: vdx passes
  `/vdm:intercom` as its prompt, and a transcript whose only such turn is that
  launch is passed over. So is the first turn of any session an agent started —
  the prompt of its start, a step an HQ runs with `--detach` among them: its start
  line says `started by an agent (@vdx_by …)`, and the transcript keeps it after
  the session closed. A session the user joined holds turns of theirs after
  it, and those count. A closed session of this machine is named as one, not as
  another machine's.
- **The arrival line — on by default.** On the user's next message in a
  session, the `UserPromptSubmit` hook names every letter that came into the
  inbox after that session started and has not been named in it yet — each
  once, none that a session has taken — as context of that message:
  `📬 Arrived while the user was in this session …`. Letters that were there
  at the start were named by the session-start line. This is how a letter that
  was not woken still reaches the session within minutes; answer it by the rule
  in § Receiving / picking up → "The user's pending steps come first": one line at
  the end for other mail, the same turn for this session's own letters, questions
  and steps, each in a block of its own. Off per project
  with `intercom.arrival-line: false`.
- **`pickup` offers a receipt for a letter with `waits:`**: when the sender has a
  live session, it prints `→ send a receipt to one: <session>` and the text
  `✅ intercom: <slug> picked up by <you>` — send it the same way, by the same
  rule. For any other letter it offers none, and you send none: a receipt starts
  a turn there, and nobody's work waits on it.
- **`sent` shows your side**: every letter you wrote that is still unpicked,
  its age, and who can be woken right now. The session-start line adds
  `📤 N of your letters lie unpicked for 3+ days` when there are any. A
  recipient with no live session can only be reached by their next `check` —
  or by the user, who can be told.
- **A letter the recipient deferred is read, not unpicked.** `release --note`
  (and `step`) writes `deferred: <time> <note>` into the envelope; its
  `status:` stays `pending` until `pickup`. `sent` prints such a letter as *read,
  and deferred by the recipient* with the note, offers no wake and no start,
  and the `📤` line does not count it: a wake ends no wait the note names — the
  intercom session it starts finds the letter deferred and closes with nothing
  done. Tell the user what the note says. A letter filed into a crystal is
  released with a note naming the crystal, so the sender learns where it went.
- **No live session here is not none anywhere.** When the recipient has no
  live session on this machine, `sent` — and `send`, when there is something to
  say — names where one was last active: *"on `<machine>` one was active 3 min
  ago; it cannot be woken from here"*, from the transcripts, which travel between
  the user's machines and carry the session-start line with the machine in it. A
  focused one is named as focused; a session started before that line named its
  machine is *"not recorded"*; nothing in the last 12 hours is said as such. It
  says *active*, never *live*: a transcript does not record that its session
  closed. Field case (2026-10-20): `sent` said "no live session" for a recipient
  whose session had been open on the user's other machine for two days, its
  transcript written that minute.

A harness without cross-session messages, or a machine where the recipient has
no live session and none is seen elsewhere, behaves as before: nothing is
printed by `send`, and nothing is required. Live sessions are read from the harness's own session files
(`${CLAUDE_CONFIG_DIR:-~/.claude}/sessions/`); a copy synced from another
machine, a dead process or a missing socket never counts as live, and your own
session is never listed.

### A mention gone stale — the session that named a letter hears it was taken

Field case (2026-11-03): one session told the user "I wait for your word on X",
another took X a minute later, and the sentence stayed the last thing on the user's
screen, read as a question nobody was asking any more. It was true when said, so no
rule of text can help.

- **The signal is a comparison, and nothing is stored:** the time of a session's
  last answer in its transcript against the time in the letter's `taken:` mark. An
  answer before the mark that names the slug, as a whole word, has gone stale. An
  answer after it means the session has spoken since, and the signal is out.
- **`take`, `pickup`, `pickup --grow` and `reply`** print each such session on this
  machine and the pointer for it: send it in the same turn with your cross-session
  message tool. `pickup` and `reply` of a letter with no mark write one first.
- **Idle or `shell`: at once, quiet window or not.** This is the one exception to
  § Delivery is not receipt → "Not a session the user may be at": the window keeps
  someone else's letter off the user's screen, and this sentence is on it already,
  from that session. Any other status is not woken.
- **The session that hears says so to the user in one line, nothing more.**
- **Engaged, or on the user's other machine:** one line with the user's next message
  there, from the arrival hook, which reads the inbox and the last week of the
  archive. It holds in a focused or a quiet session and with an empty inbox, and
  `intercom.arrival-line: false` turns it off.
- **Handed to a live focused session with `topic`:** the pointer goes to the idle ones
  only; the letter has no mark yet, and that session's `take` reaches the rest.
- **A focused session hears too:** the sentence is its own. An intercom session does
  not: nobody sits at it.
