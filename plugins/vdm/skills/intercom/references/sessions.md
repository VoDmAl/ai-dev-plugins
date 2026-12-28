# intercom — focused sessions, a focused session's topic, an answer to the session that asked

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### Focused sessions — deaf to mail

A session started with `vdx ai --focused` carries `VDX_FOCUSED=1` and works on
its own task. The user's words: a mode in which the session does not go reading
letters on its own and nobody nudges it. Field case (2026-10-08): a session the
user had opened as "isolated, without intercom" was woken twice, because it was
where the user had typed last; after the first pointer it went off to read what
nobody had asked it to.

- **Nobody wakes it** — except with a letter on its topic (§ A focused session's
  topic), an answer to a letter it wrote (§ An answer goes to the session that
  asked), or a letter its own last answer named and another session took (§ A
  mention gone stale). `send`, `sent` and the receipt after `pickup` leave it out
  of the live sessions entirely. A turn the user typed into it is passed over,
  and the turn before it decides whom to wake; when the recipient has no other
  live session here, nothing is printed, as for a recipient with none.
- **It is not called to its inbox.** Its session-start line says who it is and
  that it is focused, with no count of pending letters, no letters of its own to
  chase, no request to finish the registration first. The opt-in reminder stays
  silent in it.
- **Letters still arrive.** They lie in the inbox and are read when the user
  asks: `/vdm:intercom check` works as always. A focused session may send too —
  it is deaf, not mute.

The flag is read from the session's own process, not from a mark in the store:
the environment a process was started with cannot outlive the session, nor
follow a resume that started without the flag. Guards such as git-guard are not
nudges and keep working.

### A focused session's topic — the letters on it are its own

The user (2026-10-27): focused mode keeps a session on its topic and stops it
drifting; a letter on that topic the session may read and be woken with, and
the other sessions of the project leave it alone. Misses both ways are expected
— they are to be seen and made fewer.

vdx gives the topic (0.41.0): `vdx ai --focused '<topic>'`, or the agent sets it
from the user's first message, and it may change during the session. It is the
tmux option `@vdx_topic` of the agent's pane, read through the session's
process environment (`TMUX`, `TMUX_PANE`); nothing is stored here. No tmux, or no
option: a focused session with no topic, deaf as above.

- **The sender judges.** The letter is at hand on the sender's side; a focused
  session that read every letter to decide whether it is its own would be the
  leak the mode is for. `intercom.sh topics <agent>` prints the topics of that
  agent's live focused sessions on this machine, and of those active on another; `send … --topic '<topic>'`
  writes `topic:` into the envelope. A `send` without `--topic` names the topics
  there are, before any wake, with the line that names one afterwards:
  `intercom.sh topic <identity>/<slug> '<topic>'` — run it before waking anyone.
- **The measure is the session's subject** — the options, people and tasks of
  its crystal — not which session or channel started the exchange. Field case
  (2026-10-27): a focused HQ session called a correspondence another session's
  work because the neighbouring session had started it, while its subject was an
  option from its own crystal; the user corrected it — a letter on the topic that
  went past.
- **Intercom only compares.** The field against the option of a live focused
  session of the recipient on this machine, whole, after one cleaning on both
  sides (one line, single spaces); then against the sessions on another machine.
  `topics` prints a `--topic` line under each session: copy that. A value that is our own
  line copied whole — the session's name and its topic, or the topic in «» — is written as
  the topic, and `send` says so. A live topic inside any other text is not taken for it:
  the value stays as written, and for one in «» the `topic` call is printed. So does a
  topic no session is on yet (vdm 2.115.0).
- **On the user's other machine** the topic is read from the session's transcript, which
  sync brings: vdx repeats it before every message of the user's, so a topic changed
  mid-session is seen here from the next message on. The letter is that session's while
  its transcript was written inside the last 12 hours and it has not closed itself: `take`
  and the others refuse it, `check` and `sent` name the machine, and nobody is woken or
  started here for it — it cannot be reached from here. If that session is over: `--force`.
- **A letter on a live session's topic is that session's**, as a taken letter
  is, with no mark written. `take`, `pickup`, `reply` and `release` in any other
  session refuse it (`--force` only on the user's word) — but a bare `release` of your
  own mark, set before the letter became that session's, passes; `check` there says to
  leave it; `close` does not count it as open. `send` and `sent` wake that
  session alone, by the rule of any session the user may sit at: not while it is
  busy, waiting, or idle under 15 minutes — then the letter reaches it as one line
  with the user's next message there. The 15 minutes do not hold an idle session
  an agent started that the user has not joined (vdx's `@vdx_by` on its pane, no
  `@vdx_stays`): nobody sits there, and the wake line says so — nor one the user has
  left, typing after its turn ended in another session of that project or in the one
  that sends the letter. A **busy** one an agent started
  hears of the letter in the turn it is in (§ Heard mid-turn): `send` says
  `no wake needed`, or prints the wake line when that session shows no sign of the
  hook — do what the line says. No intercom session is started or woken for it. The topic changes or the session ends, and the
  letter is ordinary again.
- **In the focused session** the start line names the topic and counts the
  letters on it; the arrival line names only letters on its topic, as this
  session's own work: answer the user's message, then in the same turn take the
  letter and do your part, asking the user only what needs their decision.
  `check` marks such a letter as its own. Field case (2026-11-30): the arrival line
  gave an answer to a focused session the text of other mail — "not urgent, one
  line that it waits" — and the session said one line; the user: «Почему ты не
  чешешься?» (vdm 2.87.0).
- **Corrections are misses, and are counted.** A letter given to it off its topic
  the focused session gives back: `topic <slug> --miss '<why>'` drops `topic:`,
  writes `topic-miss: <session> <time> «<topic>» — <why>`, and prints whom the
  now ordinary letter goes to. An intercom session that finds a letter on a
  focused session's topic hands it on: `topic <slug> '<topic>'`. A letter on a
  topic that went past is recorded by its recipient or its sender:
  `topic <letter> --missed '<topic>' '<why>'`, in the inbox or the archive — one
  still in the inbox and taken by nobody is handed over too. `topic-misses
  [--since YYYY-MM-DD]` lists both marks across the store beside the number of
  letters a topic routed: the material for the review of misses with vdx.

### An answer goes to the session that asked

A reply is addressed to a project, and in a project the intercom session is woken
first and a focused session not at all. Field case (echelon, 2026-10-30): a
focused session sent two briefs and waited for the answers; both started the
intercom session, which took them, and the `pickup` of the session that asked was
refused. So the answer goes to the session that wrote the letter, while it is
there.

- **Two fields, written by `send`.** A letter carries `from-session: <id>`, the
  harness's id of the conversation that wrote it. Not a letter from an intercom
  session: whichever intercom session is live answers for it. Not a note to the
  project itself (the next item says what is one). `reply` and `send --reply-to` addressed back to that letter's
  sender carry `for-session: <id>`; a relay to a third party carries none. A
  harness that names no session writes neither, and the letter goes as without
  them.
- **A letter to another session of your own project is a letter, not a note** (vdm
  2.114.0). `send <this project>` with `--topic`, with `--for-session`, or with
  `--reply-to` on a letter another session here wrote carries `from-session`, and
  `reply`, `ask` and `step` on it go back to that session, an HQ session included — `ask`
  and `step` unless nobody sits there and the user is at the HQ session (§ A question for
  the user goes through the session that asked). A
  note — none of the three, or a letter for a time (`--at`) with only a topic — names
  no author, and those three refuse it, as they refuse a letter this very session
  wrote. A topic named afterwards (`intercom topic`) in the session that wrote the note
  adds its author. While no focused session is on the topic yet, `send` wakes nobody:
  another session would take the letter from the one it is for. Field case 2026-11-24:
  an HQ session wrote to a focused session of its project; `reply` refused the letter as
  a note, and the outcome sent around it was left lying as one.
- **A letter that continues your own** — `send --reply-to` on the letter you sent
  that same agent — inherits the `for-session` it carried, and goes to the same
  session; inside one project never to the session that writes it. One to another agent
  inherits nothing.
- **A letter to a session that answers none: `send --for-session <id>`** (vdm
  2.113.0). For a script that knows the id — the access layer telling a session that
  the letter it drafted went out. The field is there from the first write, and from
  then on everything below holds, `--waits` or not: the session alone is woken, and
  once it is gone the letter is ordinary (then `--waits` decides, as for any).
  Refused with exit 6, nothing written: not an id; this very session; a session
  known to be another project's; another id than the one `--reply-to` leads to.
  Whose a session is comes from the directories it ran in — the registry, the
  folder's own identity, a worktree's main checkout — never from the name of its
  transcript's folder; what cannot be told, or has no transcript here, is written
  with a `⚠️`. A script that must not lose the letter sends it again without the key.
- **The id, not the name.** A restart keeps it. A new conversation in the same
  process gets another, and rightly: it has none of the letter's context.
- **While that session is live here, the letter is its own,** as a taken letter
  is, with no mark written. `take`, `pickup`, `reply` and `release` in any other
  session refuse it (`--force` only on the user's word) — but a bare `release` of your
  own mark, set before the letter became that session's, passes; `check` there says to
  leave it; `close` does not count it as open. `send` and `sent` wake that session
  alone, by the rule of any session the user may sit at: not while it is busy,
  waiting, or idle under 15 minutes — then the letter reaches it as one line with
  the user's next message there. The 15 minutes do not hold it when the letter
  answered carries `waits:` — that session ended its turn on the wait, and the
  next move is its own — nor when an agent started it and the user has not joined
  it (busy, such a session hears of it mid-turn, as with a topic), nor when the user
  has left it, as with a topic. The wake line names
  which. No intercom session is started or woken for it.
- **On the user's other machine** the same holds while its transcript was written
  inside the last 12 hours: it cannot be woken from here, and `check` and the
  refusal name the machine. Whether it is still open nobody here can say, so a
  session that is over needs `--force`.
- **Once it is gone the letter is ordinary** — no mark to remove, and it goes to
  the intercom session or the session where the user typed last, as any letter
  does. `send` and `check` say so. Inside one project it goes to the project's own
  session, not to the intercom one: the live HQ session, else the next, else the next
  ordinary session, whose start line counts it.
- **In that session** the arrival line names the answer, focused or not, with a
  topic or without, as this session's own work, apart from other mail: answer the
  user's message, then in the same turn take it and do your part. Other mail stays
  "not urgent". The start line of a focused session counts such answers; `check`
  marks each as its own.

### Heard mid-turn — a session nobody sits at

One line comes to every session, the user's too: `✋ Stop work on a letter this session
took` (`receiving.md`, § Taken on two machines). The rest of this section is about letters
that arrive.

The arrival line comes with the user's next message, and two kinds of session never
get one: a session an agent started that the user has not joined, and an intercom
session, whose whole turn is one `check`. They hear of a letter while the turn runs
(vdm 2.103.0): one on the session's topic, an answer to its letter, and a letter that
continues one it has taken. One line per letter, once, with its `take`.

- **`📬 A letter came while this turn runs`: take it and read it before the next step
  outward** — a commit, a letter, a launch, your outcome. It may cancel that step.
- **It comes after a call, not during one.** A step in a 40-minute command hears when
  the command ends.
- **The end of the turn and `vdx ai --close` are checked too.** A letter that lands
  after the last call keeps the turn going; the close is refused once per letter still
  untaken. Handle it and close again. One not for this session goes back with
  `topic <slug> --miss '<why>'`.
- **A session started on an older vdm hears nothing mid-turn,** and the installed
  version does not show it. So `send` looks for the stamp that session's own hook
  leaves, and without one prints the wake line: send it, busy or not.

`intercom.arrival-line: false` turns this off with the arrival line.
