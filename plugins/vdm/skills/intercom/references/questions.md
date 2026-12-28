# intercom — a question or a step for the user on a letter

> A reference of the intercom skill (`${CLAUDE_PLUGIN_ROOT}/skills/intercom/SKILL.md`), read when the work
> at hand needs it. The dispatcher: `"${CLAUDE_PLUGIN_ROOT}/scripts/intercom.sh" <subcommand>`.

### A question for the user goes through the session that asked

The user (2026-10-28, through echelon): an intercom session mostly handles what
needs them, and nothing stops it asking through the session that started the
exchange. A line on their list at HQ reaches them at the next sheet, hours later;
the letter came from a session they may have just been in.

- **On the receiving side:** `ask <letter> --question '<as the user should read
  it>' [--option '<option>']…`. The question goes back as a letter marked
  `ask: owner`, addressed to the session that wrote your letter (§ An answer goes
  to the session that asked), and your letter is released with a note of what it
  waits for, so `close` counts it as handled. Take your next letter; do not wait.
  When the answer comes, `take` the letter again and go on with it.
- **Whose matter it is decides between that session and this project's own HQ.** A
  letter without `waits:` brought this project something of its own: the question goes to
  this project's HQ session, when there is one the user sits at — live on this machine, or
  on another where they typed within the last hour (of that one only the transcript is
  here). No such HQ session — to the author. A letter with `waits:` holds its sender's
  work: the question goes to the session that wrote it, unless the user has left that one
  for this HQ session. Left means: nothing typed there for an hour, or nobody can be asked
  through it (it is gone, an agent started it); and typed within the last hour in the HQ
  session, on either machine — one merely open does not count. No transcript of the author
  here says nothing of the user: to the author.
- **`ask` and `step` print where it went and why** (👑). In the HQ session itself nothing
  is sent: exit 3, put it to them here. From there the answer comes back to this project's
  intercom session, which takes the letter again and closes it with `reply`: that is how
  an author whose work stood hears of it.
- **`ask` decides the rest of the route.** With no HQ session to take it and no session to ask through — the letter was
  written in an intercom session, names no session, its session is gone, an agent
  started that session and the user has not joined it, or it is a note this project
  left itself — it sends nothing, exits 3,
  says which of these it is and names the way to the user's list at HQ, with the line
  that does it: the item goes there as a letter, and once it has gone yours is released
  with `for the user: …`, which `close` counts. Run it, the item worded for a reader who
  knows nothing of the matter. When this
  project is that HQ, the way is a line in its own list, not a letter; the line that
  releases yours is printed beside it. A question
  on no letter goes to that list as well. Whether the user joined is read from the
  tmux session (`@vdx_stays`); of a session on the other machine only its transcript
  is here, so there it is whether anything was typed after the launch. No tmux, no
  mark: the question goes to the session.
- **In the session that wrote the letter:** the arrival line says it apart from
  mail. This is the exception to § Receiving's "the user's pending steps come
  first": another agent holds a letter open on it, and the user's message is the
  moment they are here. Answer their message, then in the same turn read the
  question and put it to them **as written, options too, in a plain message**.
  A question dialog does not do: a choice there leaves no turn the user typed,
  and only that counts as their word, here and at the access layer.
- **The answer:** `answer <question letter> --word '<their words, verbatim>'`.
  It compares the words with what the user typed in this session after the question
  came, and sends nothing unless they stand in one message as whole words: spaces
  are collapsed, nothing else is forgiven. It carries one word: an answer the user gave
  in several messages goes as the refusal of a second `--word` prints it — a letter
  with the other words first, then the answer. A compaction's summary is the model's
  text and does not count, though the transcript marks it as the human's. The letter carries `owner-word:`, `owner-session:` (the id the
  access layer takes as `owner_session`) and `owner-machine:`. A session where the
  user answered is not an intercom session, so this link ends a chain between
  intercom sessions.
- **On receipt `check` compares the word again** with that session's transcript,
  which travels between the machines, and binds it to the question the letter
  continues: only `🗣 … found` means the word is there, after the question, in the
  session the question was put in. That is the one it went to, or the one whose `taken:`
  mark it carries. Every `⚠` — not found, no question behind the letter,
  another session (right only if the first was gone), transcript not here yet — means
  do not act on it as the user's word yet. The field alone is a claim. All this
  catches mistakes and a word retold; letters and transcripts are plain files of one
  user, so it does not stop an agent set on forging both.
- **Put and answered in another session than it went to:** take the question there first
  (`take <question letter> --force`), then `answer`. The mark says where it was put, so
  the answer passes with no `--force` of its own and the asker's `check` finds the word.
- **Decided elsewhere: take it back.** The user settled it in another session, or it is
  needed no more: the project that asked runs `ask --withdraw <question letter>` with
  `--word '<their words, verbatim>'`, compared with what they typed here as `answer`
  does, or with `--why '<how it was decided>'`, and then the letter says outright that
  it is without their word. The question itself is not touched: a letter goes beside it
  (`withdraws: <its address>`), and from then on `check`, the start line, the arrival
  line and `sent` treat the question as closed. Nobody is woken. Whoever holds it gets
  the letter with the user's next message there: a question not put yet is not put, one
  on their screen gets a line that it is settled. Your letter that waited on it is open
  again. An ordinary letter does not do it: nothing ties it to the question, and the
  user is asked what they decided already.
  A `step` is taken back the same way.
- **A question whose session went** is put by the next session the user works in:
  `check` and its start line say so. In an intercom session, and in one an agent
  started that the user has not joined, `check` sends it to the list at HQ, and the
  letter is archived with `pickup <question letter> --forwarded '<identity>/<slug of the
  letter there, or the file with the line>'`: do not ask in a pane nobody reads. The mark
  is what the asker's `check` and `chain` read: "passed on … to …, no answer yet".
- **A question is not put away with no answer.** `pickup` refuses one that nobody
  answered, took back or passed on, and prints the three ways. One passed on can still be
  answered from the archive: `answer` finds it there.
- **A step that is not a question goes the same way: `step`.** Something only the
  user does, with nothing to answer — above all opening the project's working
  session for code an intercom session leaves alone: `step <letter> --work
  '<topic>'`. Any other step: `--do '<what the user does>' [--run '<the line they
  paste>']`. The letter carries `ask: step` and goes to the session that wrote
  yours; with none, exit 3 and the way to the list at HQ, the step and its line
  printed for it, as for `ask`. Your letter waits with the note `for the user: <step>`, and
  `close` counts it as left for the user. In the session that gets it, the arrival
  line names it with 👣: answer the user's message, then tell them the step in the
  same turn, its line on a line of its own; nothing goes back, so `pickup` it once
  they have it — `answer` refuses a step. One that came before the session started
  is counted by its start line, 👣 apart from ❓ questions and 📬 answers; the
  intercom session's own start line names `step` beside the rule on code. Field case (2026-11-30): an intercom
  session released a brief "for the working session" after the user had said to
  build it now; `close` said 0 letters were left for the user, and four hours
  later they asked why nobody had told them to start anything.
